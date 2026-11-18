# Simulation outputs

Vivado writes tdl_waveforms.vcd here after sourcing TDL/scripts/export_tdl_sim_vcd.tcl. On Ubuntu, measure_tdl_sim.py writes tdl_delays.json and plot_tdl_sim.py writes plots/event_XXX.png.

These are post-implementation simulation measurements from the SDF timing model. The existing tdl_timing.csv in the parent analysis directory comes from static timing analysis of the routed checkpoint.
