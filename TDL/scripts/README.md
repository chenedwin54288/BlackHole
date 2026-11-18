# TDL analysis scripts

The routed-checkpoint scripts and simulation scripts answer different questions:

| Workflow | Run | Results |
| --- | --- | --- |
| Routed timing model | export_tdl_timing.tcl, plot_tdl_timing.py, plot_tdl_timing_range.py | TDL/analysis/tdl_timing.csv and plots |
| Post-implementation simulation | export_tdl_sim_vcd.tcl, measure_tdl_sim.py, plot_tdl_sim.py | TDL/analysis/simulation/ |

## Simulation workflow

1. In the Vivado Tcl Console, launch the post-implementation timing simulation for TDL.xpr. Then source the export script:

       launch_simulation -simset sim_1 -mode post-implementation -type timing
       source C:/Users/chen2/OneDrive/Desktop/EPFL/MA3/BlackHole/TDL/scripts/export_tdl_sim_vcd.tcl

   If the simulation is already open, only the second command is needed. The export script restarts XSim, logs the required signals from time zero, and runs through the current testbench's $finish. It writes TDL/analysis/simulation/tdl_waveforms.vcd. Vivado's WCFG stores the wave layout; its WDB stores wave values for the GUI; the VCD is the portable input for Ubuntu.

2. On Ubuntu, from the BlackHole directory:

       python3 TDL/scripts/measure_tdl_sim.py
       python3 TDL/scripts/plot_tdl_sim.py

   The analyzer writes TDL/analysis/simulation/tdl_delays.json. The plotter writes one PNG per event in TDL/analysis/simulation/plots/. Both scripts accept --input; the analyzer also accepts --output, and the plotter accepts --event and --output-dir.

The JSON contains every event and TDL0–TDL3. All timestamps and delays are in picoseconds. Each delay is destination time minus source time. The analyzer pairs known 0-to-1 transitions within each event, reports a missing edge when it cannot find one, and records unknown out-bus values separately.

The actual capture happens at each TDL-local CLK rising edge. The later changes to out/tap_regs are register-output transitions. One capture can produce many out bus changes as bits settle, so the JSON keeps both the local clock-edge count within the tap 0-to-479 propagation interval and the out-change count. Each capture records its clock-to-first-out-change and clock-to-last-out-change delays, the final one count, and whether the settled bus resembles a thermometer code.

The implemented netlist uses a shared input-buffer net and clock net for the four TDLs, so some per-bank input and clock delays can be identical. The analyzer measures each decoder's explicit out path and records whether its VCD trace matches the corresponding tap_regs bus.
