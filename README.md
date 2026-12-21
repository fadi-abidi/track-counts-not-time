# Track in counts, not in time

[![PLC tests](https://github.com/fadi-abidi/track-counts-not-time/actions/workflows/plc-tests.yml/badge.svg)](https://github.com/fadi-abidi/track-counts-not-time/actions/workflows/plc-tests.yml)

A reject diverter on a small conveyor line, driven by a real Beckhoff TwinCAT 3 PLC and simulated in Open Industry Project over a live ADS link. The PLC can decide when to push in two ways: by time or by encoder counts. Four runs at two belt speeds show why tracking should follow the belt, not the clock.

![Run 3: time mode at 0.5 m/s pushes the wrong box](media/run3_wrong_push.gif)

Full video (1 min 48 s, narrated, sound on): [media/track_counts_not_time.mp4](media/track_counts_not_time.mp4)

## No TwinCAT? Run it in your browser

**[▶ Open it in your browser](https://fadi-abidi.github.io/Portfolio/track-counts/)**: the project loads in FirstScan and starts running.

The same logic also runs in [FirstScan](https://github.com/Crossthread-ca/firstscan), with the line simulated in Structured Text and twelve TcUnit-style tests that run on every push. Two lines run side by side with the same boxes: one tracked in counts, one in time. See [firstscan/](firstscan/README.md).

## The line

Four boxes wait on an infeed conveyor: two low, two tall. The main belt carries them past an infeed photo eye (the trigger) and a high photo eye that flags the tall boxes as rejects. A diverter 2.0 m downstream must push the tall boxes onto a reject lane. The low boxes ride on to the outfeed. An exit photo eye 3.0 m after the trigger checks every box and a 3-tier stack light shows the state of the line.

![The line in Open Industry Project](media/oip_line.png)

## Two ways to decide when to push

| Mode | Rule |
|---|---|
| **Time** | Fire 1.92 s after the infeed eye: 2.0 m at the nominal 1.0 m/s, minus 80 ms of actuator lead |
| **Counts** | Latch the encoder at the infeed eye and fire when the belt has really moved 2.0 m. The actuator lead is converted to distance at the measured speed |

## Results

Four boxes per run. Same parameters in every run: only `bTimeMode` and `rSpeedSet` change.

| Run | Mode | Belt | Result | Push error |
|---|---|---|---|---|
| 1 | Counts | 1.0 m/s | ✅ 2 good shipped, 2 rejects pushed | +15 / +7 mm |
| 2 | Time | 1.0 m/s | ✅ 2 good shipped, 2 rejects pushed | −5 / −15 mm |
| 3 | Time | 0.5 m/s | ❌ pusher 1.0 m early: 2 good boxes scrapped, 2 rejects shipped, red light | −1008 / −1008 mm |
| 4 | Counts | 0.5 m/s | ✅ 2 good shipped, 2 rejects pushed | +4 / +11 mm |

At nominal speed the timer works, so it would pass commissioning. At half speed the box has only travelled 1 m when the timer runs out and the pusher hits the small box in front of it. Counts give the same result at both speeds.

All values are read from the TwinCAT GVL during the runs. The remaining scatter of about 10 to 15 mm most likely comes from the ADS update step between the simulation and the PLC.

![Results](media/results.png)

The real TwinCAT GVL at the end of run 3, recorded during the run: 2 rejects shipped (`nMissed`), 2 good boxes lost (`nLost`), push error −1008 mm. The part balance is still TRUE.

![Real TwinCAT GVL at the end of run 3](media/run3_twincat_proof.png)

## What the PLC does

The PLC task runs every 2 ms. Besides the encoder latch, the program has:

- **A queue** of up to 10 parts, each with its ID, reject flag, latched position and elapsed time.
- **Actuator lead compensation**: in count mode the 80 ms lead is converted to distance with the speed measured from the encoder (first-order filter).
- **Exit verification**: the exit eye matches each box to the part expected there within 0.25 m. A reject at the exit counts as `nMissed`, an unexpected box as `nUnknown`.
- **Lost parts**: a part that never reaches the exit counts as `nRejected` if it was pushed, otherwise as `nLost`.
- **Part balance**: `nTracked = nGood + nRejected + nMissed + nLost + nInQueue`. `bBalanceOK` proves that every box is accounted for. In run 3 the balance still adds up: the PLC knows exactly what went wrong.
- **Stack light**: red on an escaped reject, a lost or unknown part or a wrong balance. Amber during each push. Green when running with no fault.
- **Clean restart**: a backward jump of the simulated encoder (Stop and Play in the simulator) clears the queue and the counters.
- **Diagnostics**: `rLastError_mm` is where the part really was when the pusher fired, `rExitError_mm` the same at the exit eye.

```iecst
// at the infeed eye: store the belt position with the part
aParts[i].lrLatchPos := lrEncPos_m;
aParts[i].bReject    := GVL.bPE_Tall;

// count mode: fire on distance
lrTravel := lrEncPos_m - aParts[i].lrLatchPos;
bFire := lrTravel + lrSpeedFilt * (lrActuatorLead_s + 0.5 * lrCycle_s) >= lrTarget;

// time mode: fire on the clock, as if the belt always ran at nominal speed
bFire := aParts[i].lrElapsed >= lrTarget / lrNominalSpeed - lrActuatorLead_s;
```

MAIN logged in with live values:

![TwinCAT MAIN online](media/twincat_main_online.png)

## Repository

| Folder | Content |
|---|---|
| `plc/` | Full Structured Text source: DUT `ST_Part`, `GVL`, `MAIN` |
| `sim/` | Open Industry Project scene |
| `docs/` | Build and commissioning guide (PDF): scene, tag map, tests, problems and fixes |
| `media/` | Video, GIF and stills |
| `firstscan/` | The same logic as a function block, a simulated line in ST and twelve unit tests, for the browser and the command line |
| `.github/workflows/` | Runs FirstScan's check and tests on every push |

## Run it yourself

1. **TwinCAT 3** (XAE 3.1.4024 or newer). Create a Standard PLC project and paste `ST_Part`, `GVL` and `MAIN` from `plc/`. Set the PlcTask to 2 ms. Activate the configuration, log in and start the PLC. The User Mode Runtime is the easiest way to run it on a laptop.
2. **Open Industry Project**, Windows desktop app (the browser version cannot reach an external PLC). Open the scene from `sim/`.
3. In the OIP PLC panel: Controller Properties > An external PLC > ADS, tags by name (a TwinCAT PLC). Leave the AMS Net ID empty for a local runtime, port 851. Click "Read the PLC's tags again".

   ![OIP Controller Properties: ADS, port 851](media/oip_ads_settings.png)

4. In TwinCAT write `GVL.bRun := TRUE`, choose `bTimeMode` and `rSpeedSet`, then press Play in OIP.

## Tag map

| OIP part | Tag | Direction |
|---|---|---|
| CV_Main | `GVL.bRunConveyor`, `GVL.rSpeedConveyor` | read by OIP |
| CV_Main | `GVL.rEncoderSim` (encoder, m) | written by OIP |
| CV_Infeed | `GVL.bRunConveyor`, `GVL.rSpeedInfeed` (half speed, creates the gaps) | read by OIP |
| CV_Reject, CV_Outfeed | `GVL.bRunConveyor`, `GVL.rSpeedConveyor` | read by OIP |
| PE_Infeed, PE_Tall, PE_Exit | `GVL.bPE_Infeed`, `GVL.bPE_Tall`, `GVL.bPE_Exit` | written by OIP |
| Diverter | `GVL.bDivert` | read by OIP |
| Stack light | `GVL.nLampMask` (bit 0 green, bit 1 amber, bit 2 red) | read by OIP |

---

**Fadi Abidi** · Automation & Robotics Engineer · Field guide #7
