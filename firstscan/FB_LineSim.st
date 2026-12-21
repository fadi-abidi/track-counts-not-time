// The conveyor line in Structured Text, so the project runs without Open Industry Project.
// It plays the part of the 3D scene: a belt with a speed ramp and an encoder, boxes at random
// gaps (about one in three is tall = reject), three photo eyes and a pusher.
//
// It also keeps the ground truth: what really happened to every box. The tracker never
// sees these counters; the results and the tests compare the tracker with them.
//
// Positions are the leading edge of a box, in metres from the infeed eye.
FUNCTION_BLOCK FB_LineSim
VAR_INPUT
    lrCycle_s   : LREAL := 0.01;   // s, simulation step
    bRun        : BOOL;            // belt motor
    lrSpeedCmd  : LREAL;           // m/s, speed setpoint
    bDivert     : BOOL;            // pusher command from the PLC
    nSeed       : UDINT := 7;      // same seed, same boxes (read at the first call)
    lrTallShare : LREAL := 0.35;   // share of tall boxes
    bReset      : BOOL;            // clears the ground-truth counters
END_VAR
VAR_OUTPUT
    bPeInfeed       : BOOL;        // photo eye at the infeed, x = 0
    bPeTall         : BOOL;        // high photo eye, 5 cm upstream: only tall boxes break it
    bPeExit         : BOOL;        // photo eye at the end, x = 3.0 m
    lrEncoder_m     : LREAL;       // m, belt travel: the encoder
    lrSpeed         : LREAL;       // m/s, actual belt speed (it ramps)
    nSpawned        : UDINT;       // boxes put on the belt
    nRejectsPushed  : UDINT;       // tall boxes pushed off: correct
    nGoodPushed     : UDINT;       // short boxes pushed off: wrong push
    nRejectsEscaped : UDINT;       // tall boxes that reached the end: escape
    nGoodOut        : UDINT;       // short boxes that reached the end: correct
    nAirStrokes     : UDINT;       // pusher strokes that hit nothing
END_VAR
VAR CONSTANT
    MAX_BOX    : INT   := 15;      // 16 places, about twice what fits on the belt
    BOX_LEN    : LREAL := 0.30;    // m
    X_SPAWN    : LREAL := -0.40;   // m, where a new box appears, upstream of the eyes
    X_TALL     : LREAL := -0.05;   // m, the high photo eye
    X_EXIT     : LREAL := 3.0;     // m, the exit eye
    X_DIVERT   : LREAL := 2.0;     // m, leading-edge position for a centred push
    PUSH_TOL   : LREAL := 0.10;    // m, the plate catches a box whose leading edge is this close
    X_END      : LREAL := 3.6;     // m, end of the belt
    ACT_LEAD   : LREAL := 0.08;    // s, from the command edge to the plate touching the box
    ACCEL      : LREAL := 2.0;     // m/s², belt ramp
    PITCH_MIN  : LREAL := 0.70;    // m, shortest distance between two leading edges
    PITCH_MAX  : LREAL := 1.20;    // m, longest
END_VAR
VAR
    aX           : ARRAY[0..MAX_BOX] OF LREAL;   // leading edge of each box, m
    aTall        : ARRAY[0..MAX_BOX] OF BOOL;
    aOn          : ARRAY[0..MAX_BOX] OF BOOL;    // the box is on the belt
    bFirstCall   : BOOL := TRUE;
    nRand        : UDINT;
    lrTargetSpd  : LREAL;
    lrMove       : LREAL;          // m, belt travel in this step
    lrSinceSpawn : LREAL;          // m, belt travel since the last box
    lrNextGap    : LREAL;          // m, belt travel until the next box
    bStroke      : BOOL;           // the plate is on its way to the belt
    lrStroke     : LREAL;          // s, since the command edge
    lrBest       : LREAL;
    rtDivert     : R_TRIG;
    i            : INT;
    k            : INT;
END_VAR

IF bFirstCall THEN
    nRand := nSeed MOD 139968;
    lrNextGap := 0;                 // the first box comes at once
    bFirstCall := FALSE;
END_IF
IF bReset THEN
    nSpawned := 0;
    nRejectsPushed := 0;
    nGoodPushed := 0;
    nRejectsEscaped := 0;
    nGoodOut := 0;
    nAirStrokes := 0;
END_IF

// 1. Belt speed with a ramp, then the encoder
lrTargetSpd := SEL(bRun, 0.0, MAX(lrSpeedCmd, 0.0));
IF lrSpeed < lrTargetSpd THEN
    lrSpeed := MIN(lrSpeed + ACCEL * lrCycle_s, lrTargetSpd);
ELSE
    lrSpeed := MAX(lrSpeed - ACCEL * lrCycle_s, lrTargetSpd);
END_IF
lrMove := lrSpeed * lrCycle_s;
lrEncoder_m := lrEncoder_m + lrMove;

// 2. The boxes ride the belt and fall off its end
FOR i := 0 TO MAX_BOX DO
    IF aOn[i] THEN
        aX[i] := aX[i] + lrMove;
        IF aX[i] - BOX_LEN > X_END THEN
            aOn[i] := FALSE;
            IF aTall[i] THEN
                nRejectsEscaped := nRejectsEscaped + 1;
            ELSE
                nGoodOut := nGoodOut + 1;
            END_IF
        END_IF
    END_IF
END_FOR

// 3. A new box once the gap behind the previous one is long enough
lrSinceSpawn := lrSinceSpawn + lrMove;
IF lrSinceSpawn >= lrNextGap THEN
    FOR i := 0 TO MAX_BOX DO
        IF NOT aOn[i] THEN
            aOn[i]   := TRUE;
            aX[i]    := X_SPAWN;
            aTall[i] := Rand() < lrTallShare;
            nSpawned := nSpawned + 1;
            EXIT;
        END_IF
    END_FOR
    lrSinceSpawn := 0;
    lrNextGap := PITCH_MIN + (PITCH_MAX - PITCH_MIN) * Rand();
END_IF

// 4. The pusher: the plate reaches the belt ACT_LEAD after the command edge
//    and pushes off whatever box is in front of it
rtDivert(CLK := bDivert);
IF rtDivert.Q THEN
    bStroke := TRUE;
    lrStroke := 0;
END_IF
IF bStroke THEN
    lrStroke := lrStroke + lrCycle_s;
    IF lrStroke >= ACT_LEAD THEN
        bStroke := FALSE;
        k := -1;
        lrBest := PUSH_TOL;
        FOR i := 0 TO MAX_BOX DO
            IF aOn[i] AND ABS(aX[i] - X_DIVERT) <= lrBest THEN
                lrBest := ABS(aX[i] - X_DIVERT);
                k := i;
            END_IF
        END_FOR
        IF k >= 0 THEN
            aOn[k] := FALSE;
            IF aTall[k] THEN
                nRejectsPushed := nRejectsPushed + 1;
            ELSE
                nGoodPushed := nGoodPushed + 1;
            END_IF
        ELSE
            nAirStrokes := nAirStrokes + 1;
        END_IF
    END_IF
END_IF

// 5. The photo eyes: a box covers [leading edge - BOX_LEN, leading edge]
bPeInfeed := FALSE;
bPeTall := FALSE;
bPeExit := FALSE;
FOR i := 0 TO MAX_BOX DO
    IF aOn[i] THEN
        IF aX[i] >= 0.0 AND aX[i] - BOX_LEN <= 0.0 THEN
            bPeInfeed := TRUE;
        END_IF
        IF aTall[i] AND aX[i] >= X_TALL AND aX[i] - BOX_LEN <= X_TALL THEN
            bPeTall := TRUE;
        END_IF
        IF aX[i] >= X_EXIT AND aX[i] - BOX_LEN <= X_EXIT THEN
            bPeExit := TRUE;
        END_IF
    END_IF
END_FOR

// Pseudo-random number between 0 and 1. Small and repeatable: the same seed gives the same boxes.
METHOD Rand : LREAL
nRand := (nRand * 3877 + 29573) MOD 139968;     // every product stays below 2^31
Rand := UDINT_TO_LREAL(nRand) / 139968.0;
END_METHOD
END_FUNCTION_BLOCK
