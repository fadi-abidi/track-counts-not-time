// Settings and results of the demo. Change the settings in the watch list.
// Line A tracks in counts, line B in time. Both get the same boxes at the same speed.
{attribute 'qualified_only'}
VAR_GLOBAL
    // Operator
    bRun            : BOOL  := TRUE;
    bSpeedProfile   : BOOL  := TRUE;    // TRUE: 1.0 m/s and 0.5 m/s, 15 s each
    lrSpeedSet      : LREAL := 1.0;     // m/s, when the profile is off
    bReset          : BOOL;             // clears all counters for one cycle

    // Results
    lrSpeed         : LREAL;            // m/s, line speed setpoint right now
    nA_Correct      : UDINT;            // line A (counts): rejects pushed off
    nA_WrongPush    : UDINT;            // line A: good boxes pushed off
    nA_Escaped      : UDINT;            // line A: rejects that reached the end
    bA_Red          : BOOL;             // line A: the tracker itself sees a problem
    nB_Correct      : UDINT;            // line B (time): rejects pushed off
    nB_WrongPush    : UDINT;            // line B: good boxes pushed off
    nB_Escaped      : UDINT;            // line B: rejects that reached the end
    bB_Red          : BOOL;             // line B: the tracker itself sees a problem
END_VAR
