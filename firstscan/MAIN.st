// Runs the demo and the unit tests in the same project, so one link shows both.
// On a real machine the tests would live in a separate test project.
PROGRAM MAIN
VAR
    fbTests : FB_PartTrackerTests;    // TcUnit test suite: the results appear under Messages
END_VAR

PRG_Line();
TcUnit.RUN();
END_PROGRAM
