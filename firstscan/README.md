# Run it in your browser

This folder is the same tracking logic as `plc/`, moved into a function block, with a simulated
line written in Structured Text and twelve unit tests. It runs in
[FirstScan](https://github.com/Crossthread-ca/firstscan), an open-source engine for TwinCAT-style
Structured Text: no Windows, no TwinCAT, no licence.

## In the browser

**[▶ Open the project in one click](https://fadi-abidi.github.io/Portfolio/track-counts/)**. It loads with the Scope already set up.

Or load it yourself:

1. Open the [FirstScan playground](https://crossthread-ca.github.io/firstscan/).
2. Drop this `firstscan` folder on the page (or open the `.st` files).
3. Press **Run**.
4. Add these to the watch list: `GVL.lrSpeed`, `GVL.nA_Correct`, `GVL.nA_WrongPush`, `GVL.nA_Escaped`,
   `GVL.nB_Correct`, `GVL.nB_WrongPush`, `GVL.nB_Escaped`, `GVL.bA_Red`, `GVL.bB_Red`.

Two identical lines run side by side, with the same boxes and the same speed profile (1.0 m/s,
then 0.5 m/s, 15 s each). Line A tracks in encoder counts, line B in time. After the first slow
phase, line B starts letting rejects through and its red lamp comes on. Line A stays at zero.

The test results appear under **Messages**.

## On the command line

```sh
npx firstscan check firstscan
npx firstscan test firstscan
```

The same two commands run on GitHub for every push (`.github/workflows/plc-tests.yml`).

## What is in it

| File | What it is |
| --- | --- |
| `FB_PartTracker.st` | The tracking logic from `plc/`, as a function block with inputs and outputs |
| `FB_LineSim.st` | The line: belt with a speed ramp and an encoder, boxes at random gaps, three photo eyes, a pusher. It also keeps the ground truth for every box |
| `PRG_Line.st` | The demo: line A in counts, line B in time |
| `FB_PartTrackerTests.st` | Twelve tests: nine on the tracker alone, three against the simulated line for 60 s |
| `GVL.st`, `ST_Part.st`, `MAIN.st` | Settings and results, the part record, the entry point |

## Changes from v2.1

- All timing uses the cycle time passed in, including the diverter pulse, so the tests can run
  the logic faster than real time and get the same result.
- The first call takes the encoder as it is, so there is no false speed spike at start-up.
- A full queue is counted (`nOverflow`) and turns the lamp red. In v2.1 the eleventh part on the
  belt was dropped without a trace. Writing the tests is what showed it.

The tests run in the same project as the demo so that one link shows both. On a real machine they
would live in a separate test project.
