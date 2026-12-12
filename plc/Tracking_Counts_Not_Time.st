(* ============================================================
   Track in counts, not in time
   TwinCAT 3 + Open Industry Project home project
   Fadi Abidi, v2.1 (final: reject lane, stack light, tuned offset)

   Paste each block into its own object in the TwinCAT PLC project:
   DUTs > ST_Part, GVLs > GVL, POUs > MAIN
   ============================================================ *)


(* ---------- DUT: ST_Part ---------- *)
TYPE ST_Part :
STRUCT
	bValid      : BOOL;     // slot in use
	nId         : UDINT;    // part ID, given at the trigger
	bReject     : BOOL;     // tall box = reject
	lrLatchPos  : LREAL;    // virtual encoder position at the trigger [m]
	lrElapsed   : LREAL;    // time since the trigger [s], used only in time mode
	bDiverted   : BOOL;     // diverter already fired for this part
END_STRUCT
END_TYPE


(* ---------- GVL ---------- *)
{attribute 'qualified_only'}
VAR_GLOBAL
	// Inputs from the simulation
	bPE_Infeed      : BOOL;     // photo eye at the infeed (trigger)
	bPE_Tall        : BOOL;     // high photo eye, 5 cm upstream of the infeed eye
	bPE_Exit        : BOOL;     // photo eye at the end of the belt
	rEncoderSim     : REAL;     // m, belt position from the OIP encoder tag

	// Outputs to the simulation
	bRunConveyor    : BOOL;
	rSpeedConveyor  : REAL;     // m/s, main, outfeed and reject conveyors
	rSpeedInfeed    : REAL;     // m/s, infeed conveyor (slower: opens a gap between boxes)
	bDivert         : BOOL;     // diverter / pusher command
	bLampGreen      : BOOL;     // stack light: running, every part accounted for
	bLampAmber      : BOOL;     // stack light: reject being pushed off
	bLampRed        : BOOL;     // stack light: a reject escaped or a part is missing
	nLampMask       : INT;      // stack light for OIP (Lamp Bitmask Tag): bit0 green, bit1 amber, bit2 red

	// Operator (set from the watch window)
	bRun            : BOOL;
	rSpeedSet       : REAL := 1.0;      // m/s
	bSpeedProfile   : BOOL;             // TRUE: speed alternates 1.0 / 0.5 m/s every 15 s
	bTimeMode       : BOOL;             // FALSE: track in counts, TRUE: track in time
	bUseSimEncoder  : BOOL := TRUE;     // TRUE: real encoder, FALSE: virtual (speed x time)
	bResetCounters  : BOOL;

	// Diagnostics (show these in the video)
	nTracked        : UDINT;    // parts latched at the infeed
	nGood           : UDINT;    // good parts seen at the exit
	nRejected       : UDINT;    // rejects pushed off before the exit
	nMissed         : UDINT;    // rejects seen at the exit = escape
	nLost           : UDINT;    // never seen at the exit and not pushed off (fell, jam)
	nUnknown        : UDINT;    // exit eye saw a part the queue does not know
	nInQueue        : UDINT;    // parts still on the belt
	bBalanceOK      : BOOL;     // tracked = good + rejected + missed + lost + in queue
	nDiverted       : UDINT;    // diverter strokes
	rLastError_mm   : REAL;     // where the part will be when the plate hits it, vs target
	rExitError_mm   : REAL;     // tracking error measured at the exit eye
	rSpeedMeas      : REAL;     // m/s, belt speed measured from the encoder
END_VAR


(* ---------- POU: MAIN ---------- *)
PROGRAM MAIN
VAR
	fbTaskIdx        : GETCURTASKINDEX;     // Tc2_System
	lrCycle_s        : LREAL;               // task cycle time, s
	lrEncPos_m       : LREAL;               // belt position, m (real or virtual encoder)
	lrEncPrev        : LREAL;               // encoder value of the previous cycle
	lrSpeedFilt      : LREAL;               // belt speed measured from the encoder, m/s
	lrLead           : LREAL;               // distance the part travels before the plate reaches it, m
	lrTarget         : LREAL;               // travel at which the plate must hit the part, m
	bNewRun          : BOOL;                // simulator restarted
	aParts           : ARRAY[0..9] OF ST_Part;
	nNextId          : UDINT := 1;
	nInQueue         : UDINT;
	i                : INT;
	k                : INT;
	lrTravel         : LREAL;
	lrBest           : LREAL;
	rtInfeed         : R_TRIG;
	rtExit           : R_TRIG;
	tonPulse         : TON;
	tonProfile       : TON;
	bSlow            : BOOL;
	bFire            : BOOL;

	// Parameters: measure them in your scene
	lrDistToDiverter : LREAL := 2.0;        // m, infeed eye to the divert point (leading edge)
	lrDistToExit     : LREAL := 3.0;        // m, infeed eye to exit eye
	lrDivertOffset   : LREAL := -0.010;     // m, tuned once at commissioning (centres the push error)
	lrActuatorLead_s : LREAL := 0.08;       // s, from the command to the plate touching the part (calibrate)
	lrExitWindow     : LREAL := 0.25;       // m, accepted error when matching a part at the exit
	lrNominalSpeed   : LREAL := 1.0;        // m/s, the speed the time mode was "tuned" at
	lrInfeedRatio    : LREAL := 0.5;        // infeed speed / main speed (0.5 = gap of one box length)
	tDivertPulse     : TIME  := T#400MS;
END_VAR

// 1. Cycle time of this task, in seconds
fbTaskIdx();
lrCycle_s := UDINT_TO_LREAL(_TaskInfo[fbTaskIdx.index].CycleTime) * 1.0E-7;

// 2. Line speed: fixed, or a profile that changes every 15 s
tonProfile(IN := GVL.bSpeedProfile AND NOT tonProfile.Q, PT := T#15S);
IF tonProfile.Q THEN
	bSlow := NOT bSlow;
END_IF
IF GVL.bSpeedProfile THEN
	GVL.rSpeedSet := SEL(bSlow, 1.0, 0.5);
END_IF
GVL.bRunConveyor   := GVL.bRun;
GVL.rSpeedConveyor := SEL(GVL.bRun, 0.0, GVL.rSpeedSet);
GVL.rSpeedInfeed   := GVL.rSpeedConveyor * LREAL_TO_REAL(lrInfeedRatio);

// 3. Encoder: real (from the simulator) or virtual (speed x time)
IF GVL.bUseSimEncoder THEN
	lrEncPos_m := REAL_TO_LREAL(GVL.rEncoderSim);
ELSE
	lrEncPos_m := lrEncPos_m + REAL_TO_LREAL(GVL.rSpeedConveyor) * lrCycle_s;
END_IF

// 3b. Simulator restarted: the encoder jumped back, so this is a new run
bNewRun := lrEncPos_m < lrEncPrev - 0.1;

// 3c. Belt speed measured from the encoder, first-order filter (tau = 0.2 s)
IF bNewRun THEN
	lrSpeedFilt := 0;
ELSIF lrCycle_s > 0 THEN
	lrSpeedFilt := lrSpeedFilt + (lrCycle_s / (lrCycle_s + 0.2)) * ((lrEncPos_m - lrEncPrev) / lrCycle_s - lrSpeedFilt);
END_IF
lrEncPrev := lrEncPos_m;
GVL.rSpeedMeas := LREAL_TO_REAL(lrSpeedFilt);

// 3d. New run or operator reset: empty the queue and the counters
IF bNewRun OR GVL.bResetCounters THEN
	FOR i := 0 TO 9 DO
		aParts[i].bValid := FALSE;
	END_FOR
	GVL.nTracked := 0;
	GVL.nGood := 0;
	GVL.nRejected := 0;
	GVL.nMissed := 0;
	GVL.nLost := 0;
	GVL.nUnknown := 0;
	GVL.nDiverted := 0;
	GVL.rLastError_mm := 0;
	GVL.rExitError_mm := 0;
	GVL.bResetCounters := FALSE;
END_IF

// 4. Latch the encoder at the trigger, with the part data
rtInfeed(CLK := GVL.bPE_Infeed);
IF rtInfeed.Q THEN
	FOR i := 0 TO 9 DO
		IF NOT aParts[i].bValid THEN
			aParts[i].bValid     := TRUE;
			aParts[i].nId        := nNextId;
			aParts[i].bReject    := GVL.bPE_Tall;
			aParts[i].lrLatchPos := lrEncPos_m;
			aParts[i].lrElapsed  := 0;
			aParts[i].bDiverted  := FALSE;
			nNextId      := nNextId + 1;
			GVL.nTracked := GVL.nTracked + 1;
			EXIT;
		END_IF
	END_FOR
END_IF

// 5. Track every part and fire the diverter
//    Counts: fire when the part WILL be on target as the plate arrives (measured speed x lead)
//    Time:   fire after a fixed delay, tuned once at the nominal speed
lrTarget := lrDistToDiverter + lrDivertOffset;
lrLead   := lrSpeedFilt * (lrActuatorLead_s + 0.5 * lrCycle_s);
bFire    := FALSE;
nInQueue := 0;
FOR i := 0 TO 9 DO
	IF aParts[i].bValid THEN
		aParts[i].lrElapsed := aParts[i].lrElapsed + lrCycle_s;
		lrTravel := lrEncPos_m - aParts[i].lrLatchPos;

		IF aParts[i].bReject AND NOT aParts[i].bDiverted THEN
			IF (NOT GVL.bTimeMode AND lrTravel + lrLead >= lrTarget)
			OR (GVL.bTimeMode AND aParts[i].lrElapsed >= lrTarget / lrNominalSpeed - lrActuatorLead_s) THEN
				bFire := TRUE;
				aParts[i].bDiverted := TRUE;
				GVL.nDiverted := GVL.nDiverted + 1;
				GVL.rLastError_mm := LREAL_TO_REAL((lrTravel + lrSpeedFilt * lrActuatorLead_s - lrTarget) * 1000.0);
			END_IF
		END_IF

		// Well past the exit and never seen by the exit eye: the part left the belt
		IF lrTravel > lrDistToExit + 1.0 THEN
			IF aParts[i].bDiverted THEN
				GVL.nRejected := GVL.nRejected + 1;     // pushed off as planned
			ELSE
				GVL.nLost := GVL.nLost + 1;             // fell off or jammed: alarm on a real line
			END_IF
			aParts[i].bValid := FALSE;
		ELSE
			nInQueue := nInQueue + 1;
		END_IF
	END_IF
END_FOR

// 6. Diverter pulse
IF bFire THEN
	GVL.bDivert := TRUE;
	tonPulse(IN := FALSE);
END_IF
tonPulse(IN := GVL.bDivert, PT := tDivertPulse);
IF tonPulse.Q THEN
	GVL.bDivert := FALSE;
END_IF

// 7. Exit check: which tracked part just reached the exit eye?
rtExit(CLK := GVL.bPE_Exit);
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
		GVL.rExitError_mm := LREAL_TO_REAL(((lrEncPos_m - aParts[k].lrLatchPos) - lrDistToExit) * 1000.0);
		IF aParts[k].bReject THEN
			GVL.nMissed := GVL.nMissed + 1;     // a reject reached the exit: escape
		ELSE
			GVL.nGood := GVL.nGood + 1;
		END_IF
		aParts[k].bValid := FALSE;
		IF nInQueue > 0 THEN
			nInQueue := nInQueue - 1;
		END_IF
	ELSE
		GVL.nUnknown := GVL.nUnknown + 1;      // the queue does not know this part
	END_IF
END_IF

// 8. Part balance: every tracked part must be accounted for
GVL.nInQueue   := nInQueue;
GVL.bBalanceOK := GVL.nTracked = GVL.nGood + GVL.nRejected + GVL.nMissed + GVL.nLost + nInQueue;

// 9. Stack light
GVL.bLampRed   := GVL.nMissed > 0 OR GVL.nLost > 0 OR GVL.nUnknown > 0 OR NOT GVL.bBalanceOK;
GVL.bLampAmber := GVL.bDivert;
GVL.bLampGreen := GVL.bRun AND NOT GVL.bLampRed;
GVL.nLampMask  := BOOL_TO_INT(GVL.bLampGreen)
               + 2 * BOOL_TO_INT(GVL.bLampAmber)
               + 4 * BOOL_TO_INT(GVL.bLampRed);

