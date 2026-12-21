// Two identical lines side by side: the same boxes, the same speed profile.
// Line A tracks in counts, line B in time. Watch GVL.nA_* and GVL.nB_*.
PROGRAM PRG_Line
VAR
    fbTask     : GETCURTASKINDEX;
    lrCycle_s  : LREAL;
    tonProfile : TON;
    bSlow      : BOOL;
    lrSpeed    : LREAL;
    fbLineA    : FB_LineSim;
    fbTrackA   : FB_PartTracker;
    fbLineB    : FB_LineSim;
    fbTrackB   : FB_PartTracker := (bTimeMode := TRUE);
END_VAR

// 1. Cycle time of this task, in seconds
fbTask();
lrCycle_s := UDINT_TO_LREAL(_TaskInfo[fbTask.index].CycleTime) * 1.0E-7;

// 2. Line speed: fixed, or 1.0 and 0.5 m/s, 15 s each
tonProfile(IN := GVL.bSpeedProfile AND NOT tonProfile.Q, PT := T#15S);
IF tonProfile.Q THEN
    bSlow := NOT bSlow;
END_IF
IF GVL.bSpeedProfile THEN
    lrSpeed := SEL(bSlow, 1.0, 0.5);
ELSE
    lrSpeed := GVL.lrSpeedSet;
END_IF
GVL.lrSpeed := lrSpeed;

// 3. Line A: tracked in counts
fbLineA(lrCycle_s := lrCycle_s, bRun := GVL.bRun, lrSpeedCmd := lrSpeed,
        bDivert := fbTrackA.bDivert, bReset := GVL.bReset);
fbTrackA(lrCycle_s := lrCycle_s, lrEncPos_m := fbLineA.lrEncoder_m,
         bPeInfeed := fbLineA.bPeInfeed, bPeTall := fbLineA.bPeTall, bPeExit := fbLineA.bPeExit,
         bReset := GVL.bReset);

// 4. Line B: the same boxes, tracked in time
fbLineB(lrCycle_s := lrCycle_s, bRun := GVL.bRun, lrSpeedCmd := lrSpeed,
        bDivert := fbTrackB.bDivert, bReset := GVL.bReset);
fbTrackB(lrCycle_s := lrCycle_s, lrEncPos_m := fbLineB.lrEncoder_m,
         bPeInfeed := fbLineB.bPeInfeed, bPeTall := fbLineB.bPeTall, bPeExit := fbLineB.bPeExit,
         bReset := GVL.bReset);
GVL.bReset := FALSE;

// 5. Results: the ground truth from the lines, the red lamp from the trackers
GVL.nA_Correct   := fbLineA.nRejectsPushed;
GVL.nA_WrongPush := fbLineA.nGoodPushed;
GVL.nA_Escaped   := fbLineA.nRejectsEscaped;
GVL.bA_Red       := fbTrackA.bFault;
GVL.nB_Correct   := fbLineB.nRejectsPushed;
GVL.nB_WrongPush := fbLineB.nGoodPushed;
GVL.nB_Escaped   := fbLineB.nRejectsEscaped;
GVL.bB_Red       := fbTrackB.bFault;
END_PROGRAM
