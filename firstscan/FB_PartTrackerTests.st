// Unit tests for FB_PartTracker, in the style of TcUnit (tcunit.org).
//
// The first nine drive the tracker alone with one scripted part: they finish in one cycle.
// The last three run the tracker against the simulated line for 60 s of line time,
// half a second per PLC cycle. They compare it with the ground truth.
FUNCTION_BLOCK FB_PartTrackerTests EXTENDS TcUnit.FB_TestSuite
VAR
    bUnitDone : BOOL;           // the one-cycle tests ran

    // Line tests: they run over many cycles, so their state lives here
    fbLineC   : FB_LineSim;     // counts, changing speed
    fbTrackC  : FB_PartTracker;
    lrTimeC   : LREAL;
    bDoneC    : BOOL;
    fbLineT   : FB_LineSim;     // time, changing speed
    fbTrackT  : FB_PartTracker := (bTimeMode := TRUE);
    lrTimeT   : LREAL;
    bDoneT    : BOOL;
    fbLineN   : FB_LineSim;     // time, constant nominal speed
    fbTrackN  : FB_PartTracker := (bTimeMode := TRUE);
    lrTimeN   : LREAL;
    bDoneN    : BOOL;
END_VAR

IF NOT bUnitDone THEN
    Counts_PushesOnTarget_AtNominalSpeed();
    Counts_PushesOnTarget_AtHalfSpeed();
    Time_PushesOnTarget_AtNominalSpeed();
    Time_FiresOneMetreEarly_AtHalfSpeed();
    GoodPart_IsNeverPushed();
    RejectAtExit_CountsAsMissed();
    UnknownPartAtExit_IsCounted();
    QueueFull_CountsOverflow();
    EncoderJumpBack_StartsNewRun();
    bUnitDone := TRUE;
END_IF
Line_Counts_NoMistake_AtChangingSpeed();
Line_Time_MakesMistakes_AtChangingSpeed();
Line_Time_NoMistake_AtNominalSpeed();

// ---------- helpers ----------

// One cycle of the tracker with one scripted part. lrLead is the leading edge of the part,
// which is also the belt position: the encoder reads 0 when the part reaches the infeed eye.
METHOD Step
VAR_IN_OUT
    fbT : FB_PartTracker;
END_VAR
VAR_INPUT
    lrLead : LREAL;   // m
    bTall  : BOOL;    // the part is a reject
    bGone  : BOOL;    // the part was pushed off: the exit eye will not see it
    bTime  : BOOL;    // track in time instead of counts
END_VAR
fbT(lrCycle_s := 0.01,
    lrEncPos_m := lrLead,
    bPeInfeed := lrLead >= 0.0 AND lrLead <= 0.30,
    bPeTall := bTall AND lrLead >= -0.05 AND lrLead <= 0.25,
    bPeExit := NOT bGone AND lrLead >= 3.0 AND lrLead <= 3.30,
    bTimeMode := bTime);
END_METHOD

// Line speed for the changing-speed tests: 1.0 m/s, then 0.5, 15 s each, like the demo
METHOD SpeedAt : LREAL
VAR_INPUT
    lrT : LREAL;      // s since the start of the test
END_VAR
IF lrT < 15.0 OR (lrT >= 30.0 AND lrT < 45.0) THEN
    SpeedAt := 1.0;
ELSE
    SpeedAt := 0.5;
END_IF
END_METHOD

// ---------- the tracker alone ----------

METHOD Counts_PushesOnTarget_AtNominalSpeed
VAR
    fbT : FB_PartTracker;
    n   : INT;
END_VAR
TEST('Counts_PushesOnTarget_AtNominalSpeed');
FOR n := -3 TO 500 DO                                   // 1.0 m/s: 10 mm per 10 ms cycle
    Step(fbT, INT_TO_LREAL(n) * 0.01, TRUE, fbT.nDiverted > 0, FALSE);
END_FOR
AssertEquals_UDINT(Expected := 1, Actual := fbT.nDiverted, Message := 'one stroke for one reject');
AssertEquals_REAL(Expected := 0.0, Actual := fbT.rLastError_mm, Delta := 15.0, Message := 'push error in mm at 1.0 m/s');
AssertEquals_UDINT(Expected := 1, Actual := fbT.nRejected, Message := 'counted as pushed off');
AssertFalse(Condition := fbT.bFault, Message := 'red lamp');
TEST_FINISHED();
END_METHOD

METHOD Counts_PushesOnTarget_AtHalfSpeed
VAR
    fbT : FB_PartTracker;
    n   : INT;
END_VAR
TEST('Counts_PushesOnTarget_AtHalfSpeed');
FOR n := -6 TO 1000 DO                                  // 0.5 m/s: 5 mm per cycle
    Step(fbT, INT_TO_LREAL(n) * 0.005, TRUE, fbT.nDiverted > 0, FALSE);
END_FOR
AssertEquals_UDINT(Expected := 1, Actual := fbT.nDiverted, Message := 'one stroke for one reject');
AssertEquals_REAL(Expected := 0.0, Actual := fbT.rLastError_mm, Delta := 15.0, Message := 'push error in mm at 0.5 m/s');
AssertEquals_UDINT(Expected := 1, Actual := fbT.nRejected, Message := 'counted as pushed off');
AssertFalse(Condition := fbT.bFault, Message := 'red lamp');
TEST_FINISHED();
END_METHOD

METHOD Time_PushesOnTarget_AtNominalSpeed
VAR
    fbT : FB_PartTracker;
    n   : INT;
END_VAR
TEST('Time_PushesOnTarget_AtNominalSpeed');
FOR n := -3 TO 500 DO
    Step(fbT, INT_TO_LREAL(n) * 0.01, TRUE, fbT.nDiverted > 0, TRUE);
END_FOR
AssertEquals_UDINT(Expected := 1, Actual := fbT.nDiverted, Message := 'one stroke for one reject');
AssertEquals_REAL(Expected := 0.0, Actual := fbT.rLastError_mm, Delta := 15.0, Message := 'the timer is right at the speed it was tuned at');
AssertFalse(Condition := fbT.bFault, Message := 'red lamp');
TEST_FINISHED();
END_METHOD

METHOD Time_FiresOneMetreEarly_AtHalfSpeed
VAR
    fbT : FB_PartTracker;
    n   : INT;
END_VAR
TEST('Time_FiresOneMetreEarly_AtHalfSpeed');
FOR n := -6 TO 1000 DO                                  // the plate misses, so the part reaches the exit
    Step(fbT, INT_TO_LREAL(n) * 0.005, TRUE, FALSE, TRUE);
END_FOR
AssertEquals_UDINT(Expected := 1, Actual := fbT.nDiverted, Message := 'the timer still fires once');
AssertTrue(Condition := fbT.rLastError_mm < -500.0, Message := 'at half speed the timer fires about a metre early');
AssertEquals_UDINT(Expected := 1, Actual := fbT.nMissed, Message := 'the reject reaches the exit');
AssertTrue(Condition := fbT.bFault, Message := 'and the red lamp shows it');
TEST_FINISHED();
END_METHOD

METHOD GoodPart_IsNeverPushed
VAR
    fbT : FB_PartTracker;
    n   : INT;
END_VAR
TEST('GoodPart_IsNeverPushed');
FOR n := -3 TO 500 DO
    Step(fbT, INT_TO_LREAL(n) * 0.01, FALSE, FALSE, FALSE);
END_FOR
AssertEquals_UDINT(Expected := 0, Actual := fbT.nDiverted, Message := 'no stroke for a good part');
AssertEquals_UDINT(Expected := 1, Actual := fbT.nGood, Message := 'seen at the exit as good');
AssertEquals_UDINT(Expected := 0, Actual := fbT.nInQueue, Message := 'queue empty afterwards');
AssertTrue(Condition := fbT.bBalanceOK, Message := 'part balance');
AssertFalse(Condition := fbT.bFault, Message := 'red lamp');
TEST_FINISHED();
END_METHOD

METHOD RejectAtExit_CountsAsMissed
VAR
    fbT : FB_PartTracker;
    n   : INT;
END_VAR
TEST('RejectAtExit_CountsAsMissed');
FOR n := -3 TO 500 DO                                   // the stroke fires, but the part stays on the belt
    Step(fbT, INT_TO_LREAL(n) * 0.01, TRUE, FALSE, FALSE);
END_FOR
AssertEquals_UDINT(Expected := 1, Actual := fbT.nMissed, Message := 'a reject at the exit is an escape');
AssertEquals_UDINT(Expected := 0, Actual := fbT.nRejected, Message := 'not counted as pushed off');
AssertTrue(Condition := fbT.bFault, Message := 'red lamp');
TEST_FINISHED();
END_METHOD

METHOD UnknownPartAtExit_IsCounted
VAR
    fbT : FB_PartTracker;
END_VAR
TEST('UnknownPartAtExit_IsCounted');
fbT(lrCycle_s := 0.01, lrEncPos_m := 0.0, bPeExit := FALSE);
fbT(lrCycle_s := 0.01, lrEncPos_m := 0.0, bPeExit := TRUE);
AssertEquals_UDINT(Expected := 1, Actual := fbT.nUnknown, Message := 'a part the queue does not know');
AssertTrue(Condition := fbT.bFault, Message := 'red lamp');
TEST_FINISHED();
END_METHOD

METHOD QueueFull_CountsOverflow
VAR
    fbT : FB_PartTracker;
    n   : INT;
END_VAR
TEST('QueueFull_CountsOverflow');
FOR n := 1 TO 11 DO                                     // eleven triggers, the belt standing still
    fbT(lrCycle_s := 0.01, lrEncPos_m := 0.0, bPeInfeed := TRUE);
    fbT(lrCycle_s := 0.01, lrEncPos_m := 0.0, bPeInfeed := FALSE);
END_FOR
AssertEquals_UDINT(Expected := 10, Actual := fbT.nTracked, Message := 'ten places in the queue');
AssertEquals_UDINT(Expected := 1, Actual := fbT.nOverflow, Message := 'the eleventh is counted, not dropped silently');
AssertTrue(Condition := fbT.bFault, Message := 'red lamp');
TEST_FINISHED();
END_METHOD

METHOD EncoderJumpBack_StartsNewRun
VAR
    fbT : FB_PartTracker;
    n   : INT;
END_VAR
TEST('EncoderJumpBack_StartsNewRun');
FOR n := -3 TO 100 DO                                   // one good part, 1 m into the belt
    Step(fbT, INT_TO_LREAL(n) * 0.01, FALSE, FALSE, FALSE);
END_FOR
AssertEquals_UDINT(Expected := 1, Actual := fbT.nInQueue, Message := 'the part is on the belt');
fbT(lrCycle_s := 0.01, lrEncPos_m := 0.5, bPeInfeed := FALSE, bPeExit := FALSE);   // the simulator restarted
AssertEquals_UDINT(Expected := 0, Actual := fbT.nTracked, Message := 'counters cleared');
AssertEquals_UDINT(Expected := 0, Actual := fbT.nInQueue, Message := 'queue emptied');
TEST_FINISHED();
END_METHOD

// ---------- the tracker against the simulated line ----------

METHOD Line_Counts_NoMistake_AtChangingSpeed
VAR
    n : INT;
END_VAR
TEST('Line_Counts_NoMistake_AtChangingSpeed');
IF lrTimeC < 60.0 THEN
    FOR n := 1 TO 50 DO
        lrTimeC := lrTimeC + 0.01;
        fbLineC(lrCycle_s := 0.01, bRun := TRUE, lrSpeedCmd := SpeedAt(lrTimeC), bDivert := fbTrackC.bDivert);
        fbTrackC(lrCycle_s := 0.01, lrEncPos_m := fbLineC.lrEncoder_m,
                 bPeInfeed := fbLineC.bPeInfeed, bPeTall := fbLineC.bPeTall, bPeExit := fbLineC.bPeExit);
    END_FOR
ELSIF NOT bDoneC THEN
    AssertEquals_UDINT(Expected := 0, Actual := fbLineC.nGoodPushed, Message := 'good boxes pushed off');
    AssertEquals_UDINT(Expected := 0, Actual := fbLineC.nRejectsEscaped, Message := 'rejects that reached the end');
    AssertTrue(Condition := fbLineC.nRejectsPushed >= 5, Message := 'enough rejects for the test to mean something');
    AssertTrue(Condition := fbTrackC.bBalanceOK, Message := 'part balance');
    AssertFalse(Condition := fbTrackC.bFault, Message := 'red lamp');
    bDoneC := TRUE;
    TEST_FINISHED();
END_IF
END_METHOD

METHOD Line_Time_MakesMistakes_AtChangingSpeed
VAR
    n : INT;
END_VAR
TEST('Line_Time_MakesMistakes_AtChangingSpeed');
IF lrTimeT < 60.0 THEN
    FOR n := 1 TO 50 DO
        lrTimeT := lrTimeT + 0.01;
        fbLineT(lrCycle_s := 0.01, bRun := TRUE, lrSpeedCmd := SpeedAt(lrTimeT), bDivert := fbTrackT.bDivert);
        fbTrackT(lrCycle_s := 0.01, lrEncPos_m := fbLineT.lrEncoder_m,
                 bPeInfeed := fbLineT.bPeInfeed, bPeTall := fbLineT.bPeTall, bPeExit := fbLineT.bPeExit);
    END_FOR
ELSIF NOT bDoneT THEN
    AssertTrue(Condition := fbLineT.nGoodPushed + fbLineT.nRejectsEscaped > 0,
               Message := 'a timer tuned at 1.0 m/s should get it wrong at 0.5 m/s');
    AssertTrue(Condition := fbTrackT.bFault, Message := 'and the tracker should notice it');
    bDoneT := TRUE;
    TEST_FINISHED();
END_IF
END_METHOD

METHOD Line_Time_NoMistake_AtNominalSpeed
VAR
    n : INT;
END_VAR
TEST('Line_Time_NoMistake_AtNominalSpeed');
IF lrTimeN < 60.0 THEN
    FOR n := 1 TO 50 DO
        lrTimeN := lrTimeN + 0.01;
        fbLineN(lrCycle_s := 0.01, bRun := TRUE, lrSpeedCmd := 1.0, bDivert := fbTrackN.bDivert);
        fbTrackN(lrCycle_s := 0.01, lrEncPos_m := fbLineN.lrEncoder_m,
                 bPeInfeed := fbLineN.bPeInfeed, bPeTall := fbLineN.bPeTall, bPeExit := fbLineN.bPeExit);
    END_FOR
ELSIF NOT bDoneN THEN
    AssertEquals_UDINT(Expected := 0, Actual := fbLineN.nGoodPushed, Message := 'good boxes pushed off');
    AssertEquals_UDINT(Expected := 0, Actual := fbLineN.nRejectsEscaped, Message := 'rejects that reached the end');
    AssertTrue(Condition := fbLineN.nRejectsPushed >= 5, Message := 'enough rejects for the test to mean something');
    AssertFalse(Condition := fbTrackN.bFault, Message := 'red lamp');
    bDoneN := TRUE;
    TEST_FINISHED();
END_IF
END_METHOD
END_FUNCTION_BLOCK
