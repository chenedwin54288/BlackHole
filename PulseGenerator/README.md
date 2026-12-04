# Standalone Ultra96-V2 pulse generator

This Vivado 2020.2 project generates one pulse per JTAG VIO command. The pulse
width is `N × 2 ns` and the phase command is specified in picoseconds within
the 500 MHz reference period. The scheduler records a 48-bit launch cycle.
The top uses `OSERDESE3` for nominal 1 ns DDR slots and `ODELAYE3` for fine delay.

## Build

Build from this directory in a Windows Vivado command prompt.

```bat
vivado -mode batch -source scripts/build.tcl
```

The script configures `PulseGenerator.xpr` and writes `PulseGenerator.bit`,
`PulseGenerator.ltx`, `PulseGenerator.xsa`, `psu_init.tcl`, and implementation
reports under `build/`. `-tclargs --setup-only` configures the project for GUI
use without running synthesis or implementation.

## Connect and program

| Signal | Ultra96-V2 connector | FPGA pin | Standard |
|---|---|---|---|
| `trigger_out` | J4 pin 8 | N5 | LVCMOS12 |
| `reference_out` (500 MHz) | J4 pin 14 | M2 | LVCMOS12 |
| Scope ground | J4 pin 12 | GND | |

Use a J4 breakout and two high-impedance oscilloscope probes. Both signal pins
are **outputs** in this bitstream. [Avnet J4 pinout](https://www.avnet.com/wcm/connect/b85b9556-0b2a-42b3-ad6a-8dcf3eac1ff9/Ultra96-V2-HW-User-Guide-v1_3.pdf?MOD=AJPERES#page=24)

The design uses the PS `pl_clk0` at 100 MHz. If the board has already booted
with that clock enabled and the PL reset released, program the bitstream in
Vivado Hardware Manager and associate the `.ltx` file. For a bare JTAG session,
run the commands below in XSDB from the project directory. Then refresh the
device in Hardware Manager and load `build/PulseGenerator.ltx`.

```tcl
connect
targets -set -filter {name == "PSU"}
fpga build/PulseGenerator.bit
source build/psu_init.tcl
psu_init
after 1000
psu_ps_pl_isolation_removal
after 1000
psu_ps_pl_reset_config
```

[AMD Zynq UltraScale+ JTAG initialization](https://docs.amd.com/r/2020.2-English/ug1400-vitis-embedded/Debugging-Applications-on-Zynq-UltraScale-MPSoC)

## Fire a pulse

1. In Hardware Manager, add the VIO probes and confirm `ready = 1`.
2. Set `cmd_phi_ps` to **22** and `cmd_cycles` to **3** in unsigned decimal.
3. Put the scope in single-shot mode and trigger on the rising edge of `trigger_out`.
4. Toggle `arm_toggle` once, from 0 to 1 or from 1 to 0. Hold the command values
   until `busy` clears. `shot_count` increments once and `last_trigger_cycle`
   reports the launch cycle. Check for a nominal **6 ns** pulse.

`cmd_phi_ps` accepts 0 through 1,999 and `cmd_cycles` accepts 1 through 65,535.
An invalid command sets `command_error` and emits no pulse. `calibration_taps`
is the startup calibration reading at 500 ps. `applied_taps` reports the last
tap count programmed before voltage and temperature compensation resumes.

## Check phase and cycle alignment

`path_delay_ps` is the compensation for the delay from accepting a serializer
word to the **first bit** appearing at the observation point with zero
programmed delay. It includes the serializer pipeline and fixed output path.
The scheduler takes both the whole-cycle and sub-cycle portions into account.
The timestamp counts from the first 250 MHz word after startup, in units of
500 MHz cycles, and reports the cycle predicted by that compensation. The VIO
defaults to 2,000 ps as a starting value for the serializer pipeline.

For bring-up, measure several offsets relative to `reference_out`, including
phases on either side of 1,000 ps. To estimate a correction, send a pulse with
`cmd_phi_ps = 0` and `path_delay_ps = 0`. Measure its signed offset from the
nearest rising edge of `reference_out` and add that offset to the 2,000 ps
pipeline starting value. Account for scope-channel and output-pin skew in that
measurement. The timestamp is the scheduled launch cycle. Clock duty-cycle
error, path skew, delay quantization, and jitter determine the accuracy of a
22 ps command at the actual pin.

## Simulate

`scripts\simulate.cmd` runs the complete pulse generator through XSim with AMD
primitive models. The separate scheduler test also runs under Icarus Verilog.

```bash
iverilog -g2012 -s pulse_scheduler_tb -o /tmp/pulse_scheduler_tb \
  rtl/pulse_scheduler.sv rtl/pulse_delay_loader.sv sim/pulse_scheduler_tb.sv
vvp /tmp/pulse_scheduler_tb
```
