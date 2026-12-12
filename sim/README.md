# Open Industry Project scene

`TrackCounts/` is the saved Open Industry Project of the line: the conveyors, photo eyes, diverter, stack light, boxes and all the PLC tags already typed in.

1. Install the Open Industry Project desktop app for Windows (the browser version cannot reach an external PLC).
2. Copy the `TrackCounts` folder to your PC and open it as a project in OIP.
3. Start the TwinCAT PLC from `plc/`, then in the OIP PLC panel choose Controller Properties > An external PLC > ADS, tags by name (port 851, AMS Net ID empty for a local runtime).
4. Set `GVL.bRun := TRUE` in TwinCAT and press Play in OIP.
