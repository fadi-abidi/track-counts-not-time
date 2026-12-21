// Track in counts, not in time: the tracking logic of track-counts-not-time v2.1,
// moved out of MAIN into a function block so it can be tested.
//
// Changes from v2.1:
//   - no globals inside: everything comes in as inputs and goes out as outputs
//   - all timing uses lrCycle_s, including the diverter pulse (v2.1 used a TON),
//     so a test can run the logic faster than real time and get the same result
//   - the first call takes the encoder as it is (no false speed spike at start-up)
//   - a full queue is counted in nOverflow (v2.1 dropped the 11th part silently)
FUNCTION_BLOCK FB_PartTracker
VAR_INPUT
    lrCycle_s        : LREAL := 0.01;   // s, time since the previous call
    lrEncPos_m       : LREAL;           // m, belt position from the encoder
    bPeInfeed        : BOOL;            // photo eye at the infeed (trigger)
    bPeTall          : BOOL;            // high photo eye, 5 cm upstream of the infeed eye
    bPeExit          : BOOL;            // photo eye at the end of the belt
    bTimeMode        : BOOL;            // FALSE: track in counts, TRUE: track in time
    bReset           : BOOL;            // empties the queue and the counters while TRUE

    // Parameters: measure them in the scene, tune the offset once at commissioning
    lrDistToDiverter : LREAL := 2.0;    // m, infeed eye to the divert point (leading edge)
    lrDistToExit     : LREAL := 3.0;    // m, infeed eye to the exit eye
    lrDivertOffset   : LREAL := -0.010; // m, centres the push error
    lrActuatorLead_s : LREAL := 0.08;   // s, from the command to the plate touching the part
    lrExitWindow     : LREAL := 0.25;   // m, accepted error when matching a part at the exit
    lrNominalSpeed   : LREAL := 1.0;    // m/s, the speed the time mode was "tuned" at
    lrDivertPulse_s  : LREAL := 0.4;    // s, length of the diverter command
END_VAR
VAR_OUTPUT
    bDivert       : BOOL;     // diverter / pusher command
    nTracked      : UDINT;    // parts latched at the infeed
    nGood         : UDINT;    // good parts seen at the exit
    nRejected     : UDINT;    // rejects pushed off before the exit
    nMissed       : UDINT;    // rejects seen at the exit = escape
    nLost         : UDINT;    // never seen at the exit and not pushed off
    nUnknown      : UDINT;    // the exit eye saw a part the queue does not know
    nOverflow     : UDINT;    // parts not tracked because the queue was full
    nInQueue      : UDINT;    // parts still on the belt
    nDiverted     : UDINT;    // diverter strokes
    bBalanceOK    : BOOL;     // tracked = good + rejected + missed + lost + in queue
    bFault        : BOOL;     // red lamp: something is not accounted for
    rLastError_mm : REAL;     // where the part will be when the plate hits it, against the target
    rExitError_mm : REAL;     // tracking error measured at the exit eye
    rSpeedMeas    : REAL;     // m/s, belt speed measured from the encoder
END_VAR
VAR
    aParts      : ARRAY[0..9] OF ST_Part;
    bFirstCall  : BOOL := TRUE;
    bNewRun     : BOOL;       // the encoder jumped back: the simulator restarted
    lrEncPrev   : LREAL;
    lrSpeedFilt : LREAL;
    lrLead      : LREAL;      // distance the part travels before the plate reaches it, m
    lrTarget    : LREAL;      // travel at which the plate must hit the part, m
    lrTravel    : LREAL;
    lrBest      : LREAL;
    lrPulseLeft : LREAL;      // s, time left on the diverter command
    bFire       : BOOL;
    bSlotFound  : BOOL;
    nNextId     : UDINT := 1;
    nQueue      : UDINT;
    i           : INT;
    k           : INT;
    rtInfeed    : R_TRIG;
    rtExit      : R_TRIG;
END_VAR

// 1. Encoder: the first call takes it as it is, a jump back means a new run
IF bFirstCall THEN
    lrEncPrev := lrEncPos_m;
    bFirstCall := FALSE;
END_IF
bNewRun := lrEncPos_m < lrEncPrev - 0.1;

// 2. Belt speed measured from the encoder, first-order filter (tau = 0.2 s)
IF bNewRun THEN
    lrSpeedFilt := 0;
ELSIF lrCycle_s > 0 THEN
    lrSpeedFilt := lrSpeedFilt + (lrCycle_s / (lrCycle_s + 0.2)) * ((lrEncPos_m - lrEncPrev) / lrCycle_s - lrSpeedFilt);
END_IF
lrEncPrev := lrEncPos_m;
rSpeedMeas := LREAL_TO_REAL(lrSpeedFilt);

// 3. New run or reset: empty the queue and the counters
IF bNewRun OR bReset THEN
    FOR i := 0 TO 9 DO
        aParts[i].bValid := FALSE;
    END_FOR
    nTracked := 0;
    nGood := 0;
    nRejected := 0;
    nMissed := 0;
    nLost := 0;
    nUnknown := 0;
    nOverflow := 0;
    nDiverted := 0;
    rLastError_mm := 0;
    rExitError_mm := 0;
END_IF

// 4. Latch the encoder at the trigger, with the part data
rtInfeed(CLK := bPeInfeed);
IF rtInfeed.Q THEN
    bSlotFound := FALSE;
    FOR i := 0 TO 9 DO
        IF NOT aParts[i].bValid THEN
            aParts[i].bValid     := TRUE;
            aParts[i].nId        := nNextId;
            aParts[i].bReject    := bPeTall;
            aParts[i].lrLatchPos := lrEncPos_m;
            aParts[i].lrElapsed  := 0;
            aParts[i].bDiverted  := FALSE;
            nNextId    := nNextId + 1;
            nTracked   := nTracked + 1;
            bSlotFound := TRUE;
            EXIT;
        END_IF
    END_FOR
    IF NOT bSlotFound THEN
        nOverflow := nOverflow + 1;     // queue full: this part is not tracked
    END_IF
END_IF

// 5. Track every part and fire the diverter
//    Counts: fire when the part WILL be on target as the plate arrives (measured speed x lead)
//    Time:   fire after a fixed delay, tuned once at the nominal speed
lrTarget := lrDistToDiverter + lrDivertOffset;
lrLead   := lrSpeedFilt * (lrActuatorLead_s + 0.5 * lrCycle_s);
bFire    := FALSE;
nQueue   := 0;
FOR i := 0 TO 9 DO
    IF aParts[i].bValid THEN
        aParts[i].lrElapsed := aParts[i].lrElapsed + lrCycle_s;
        lrTravel := lrEncPos_m - aParts[i].lrLatchPos;

        IF aParts[i].bReject AND NOT aParts[i].bDiverted THEN
            IF (NOT bTimeMode AND lrTravel + lrLead >= lrTarget)
            OR (bTimeMode AND aParts[i].lrElapsed >= lrTarget / lrNominalSpeed - lrActuatorLead_s) THEN
                bFire := TRUE;
                aParts[i].bDiverted := TRUE;
                nDiverted := nDiverted + 1;
                rLastError_mm := LREAL_TO_REAL((lrTravel + lrSpeedFilt * lrActuatorLead_s - lrTarget) * 1000.0);
            END_IF
        END_IF

        // Well past the exit and never seen by the exit eye: the part left the belt
        IF lrTravel > lrDistToExit + 1.0 THEN
            IF aParts[i].bDiverted THEN
                nRejected := nRejected + 1;     // pushed off as planned
            ELSE
                nLost := nLost + 1;             // fell off or jammed: alarm on a real line
            END_IF
            aParts[i].bValid := FALSE;
        ELSE
            nQueue := nQueue + 1;
        END_IF
    END_IF
END_FOR

// 6. Diverter pulse, timed with lrCycle_s like everything else
IF bFire THEN
    bDivert := TRUE;
    lrPulseLeft := lrDivertPulse_s;
ELSIF bDivert THEN
    lrPulseLeft := lrPulseLeft - lrCycle_s;
    IF lrPulseLeft <= 0 THEN
        bDivert := FALSE;
    END_IF
END_IF

// 7. Exit check: which tracked part just reached the exit eye?
rtExit(CLK := bPeExit);
IF rtExit.Q THEN
    k := -1;
    lrBest := lrExitWindow;
    FOR i := 0 TO 9 DO
        IF aParts[i].bValid THEN
            lrTravel := ABS((lrEncPos_m - aParts[i].lrLatchPos) - lrDistToExit);
            IF lrTravel < lrBest THEN
                lrBest := lrTravel;
                k := i;
            END_IF
        END_IF
    END_FOR
    IF k >= 0 THEN
        rExitError_mm := LREAL_TO_REAL(((lrEncPos_m - aParts[k].lrLatchPos) - lrDistToExit) * 1000.0);
        IF aParts[k].bReject THEN
            nMissed := nMissed + 1;     // a reject reached the exit: escape
        ELSE
            nGood := nGood + 1;
        END_IF
        aParts[k].bValid := FALSE;
        IF nQueue > 0 THEN
            nQueue := nQueue - 1;
        END_IF
    ELSE
        nUnknown := nUnknown + 1;       // the queue does not know this part
    END_IF
END_IF

// 8. Part balance: every tracked part must be accounted for
nInQueue   := nQueue;
bBalanceOK := nTracked = nGood + nRejected + nMissed + nLost + nQueue;
bFault     := nMissed > 0 OR nLost > 0 OR nUnknown > 0 OR nOverflow > 0 OR NOT bBalanceOK;
END_FUNCTION_BLOCK
