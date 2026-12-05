# simplePG

An incremental pulse generator for the Ultra96-V2 (XCZU3EG, Vivado 2020.2). It reuses ADI HDL commit `7e84c2575c2ef5f7d41f6b835945f512cfcd2b98` (see `third_party/adi_hdl/UPSTREAM.md`).

## Notes

### ODDRE1: the DDR output register

#### What it is

`ODDRE1` is a flip-flop built into the I/O tile (the OLOGIC block) next to each FPGA pin. It is not in the general fabric. Its purpose is to send **two bits per clock cycle**, one in each half of the clock period. This is called DDR, for double data rate.

```text
              ┌──────────── ODDRE1 ────────────┐
   D1 ───────►│ sampled on rising C            │
              │   → driven on Q during C high  ├──► Q ──► OBUF ──► pin
   D2 ───────►│ sampled on rising C            │
              │   → driven on Q during C low   │
   C  ───────►│                                │
   SR ───────►│ reset: Q forced to SRVAL       │
              └────────────────────────────────┘
```

#### Ports and parameters

| Name | Type | Meaning |
|---|---|---|
| `C` | Input | Clock. Here it is `clk100`, the same clock as the PWM. |
| `D1` | Input | Data driven on `Q` during the first (high) half of the cycle. |
| `D2` | Input | Data driven on `Q` during the second (low) half of the cycle. |
| `SR` | Input, active high | Set/reset. While high, `Q = SRVAL`. |
| `Q` | Output | DDR output. It must go directly to an output buffer (`OBUF`/`OBUFT`/`OBUFDS`) or to an `ODELAYE3`. It cannot drive fabric logic. |
| `SRVAL` | Parameter | Value of `Q` during reset. Here it is `0`, so the pin is low. |
| `IS_C_INVERTED`, `IS_D1_INVERTED`, `IS_D2_INVERTED` | Parameters | Optional built-in inverters. All are `0` here. |
| `SIM_DEVICE` | Parameter | Selects the simulation behavior. Here it is `"ULTRASCALE_PLUS"`. |

#### Relationship between D1, D2 and the clock

UltraScale+ samples **both** `D1` and `D2` on the **rising** edge of `C`. The 7-series `ODDR` instead has a `DDR_CLK_EDGE` option and may sample `D2` on the falling edge. The Vivado 2020.2 simulation model (`data/verilog/src/unisims/ODDRE1.v`) behaves like this:

```verilog
always @(posedge C) begin  Q <= D1;  D2_saved <= D2;  end
always @(negedge C) begin  Q <= D2_saved;             end
```

```text
C        ┐__┌──┐__┌──┐__┌──┐__┌
D1 / D2  ═══╳═A1/A2═╳═B1/B2═╳════   (fabric changes after the rising edge)
Q        ───╳ A1 ╳ A2 ╳ B1 ╳ B2 ╳
            ↑ rising: show D1   ↓ falling: show the saved D2
```

The fabric only has to present a new `D1`/`D2` pair once per cycle, on the rising edge. The I/O tile does the half-cycle switching.

#### Why D1 = D2 = pulse preserves the PWM waveform

The PWM changes at most once per clock cycle, on a rising edge. If both inputs carry the same value, `Q` shows that value in both halves of the cycle. The output then changes only on rising edges, exactly like an ordinary flip-flop. The pulse keeps its **50 ns width and 1,000 ns period**, and only shifts later in time.

If you later want a half-cycle (5 ns) timing step, give `D1` and `D2` different values. This project does not do that yet.

#### Fixed latency

`ODDRE1` adds **one clock cycle (10 ns at 100 MHz)** of latency relative to the PWM register output:

- At rising edge *N*, the PWM register (`axi_pwm_gen_1`) changes `pulse`.
- At rising edge *N+1*, `ODDRE1` samples the new value and drives it on `Q`.

The latency is a constant shift. It does not change the width or the period. The real pin also adds a fixed clock-to-pad propagation delay, from the clock through `ODDRE1` and `OBUF` to the pin. Simulation does not show the real value. The Vivado timing report and the oscilloscope do.

#### Why use a dedicated I/O register (IMPORTANT)

In Stage 2, the last flip-flop was somewhere in the fabric. The route from that flip-flop to the pin depends on placement and can change between builds. `ODDRE1` sits in the I/O tile, physically next to the pad. As a result:

- The clock-to-pin delay is short and set by the silicon, so it stays the same from build to build.
- Two outputs built the same way (Stage 5) have closely matched delays. This matters for measuring the relative delay between two channels.
- It is the required input stage for `ODELAYE3` (Stage 4). `ODELAYE3.ODATAIN` must be driven from OLOGIC (`ODDRE1`/`OSERDESE3`), and the delay output then goes to the `OBUF`.

#### Reset behavior (UltraScale+)

In the Vivado 2020.2 model, asserting `SR` forces `Q = SRVAL` immediately. After `SR` goes low, the reset is held internally for **three more rising edges of `C`** before `Q` follows the data. In this design, the PWM output is low during and right after reset. Its first pulse comes about 100 cycles later, so the extra three cycles have no visible effect.

`SR` is active high, while the reset synchronizer output `reset_release[1]` is active low. The design therefore connects `.SR(~reset_release[1])`.

#### How Vivado implements it on this device

The XCZU3EG has no separate "ODDR" hardware block. In the HP I/O banks, every pin has a *bitslice* that contains a serializer (OSERDES). During `opt_design`, Vivado retargets `ODDRE1` to an `OSERDESE3` in that bitslice, configured as a 2:1 serializer. The Stage 3 implemented design shows this (**Open Implemented Design**, then search for the cell `output_register`):

```text
output_register  →  OSERDESE3 at BITSLICE_RX_TX_X0Y67 (BITSLICE_COMPONENT_RX_TX.OSERDES)
output_buffer    →  OBUF      at IOB_X2Y67           (pin N5)
```

The matching `Y67` index shows that the register sits in the I/O tile of pin N5 itself. If you search the implemented netlist for `REF_NAME == ODDRE1`, you will find nothing. Search for the `output_register` cell name instead.

#### Relation to the ADI source

ADI's `ad_data_out.v` (UltraScale/UltraScale+ branch) instantiates the same primitive:

```verilog
ODDRE1 #(.SIM_DEVICE(IODELAY_SIM_DEVICE)) i_tx_data_oddr (
  .SR(1'b0), .C(tx_clk), .D1(tx_data_n), .D2(tx_data_p), .Q(tx_data_oddr_s));
```

In ADI's code, `D1` and `D2` are two different data bits, and `SR` is tied to `0`. In this project, both inputs receive the same PWM signal, and `SR` is tied to the synchronized reset.

#### References

- AMD UG974, *UltraScale Architecture Libraries Guide* (2020.2), section on ODDRE1: https://docs.amd.com/r/2020.2-English/ug974-vivado-ultrascale-libraries/ODDRE1
- AMD UG571, *UltraScale Architecture SelectIO Resources*, chapter on Output DDR (OLOGIC).
- Vivado 2020.2 simulation model: `C:/Xilinx/Vivado/2020.2/data/verilog/src/unisims/ODDRE1.v`
- ADI `ad_data_out.v` at the pinned commit: https://github.com/analogdevicesinc/hdl/blob/7e84c2575c2ef5f7d41f6b835945f512cfcd2b98/library/xilinx/common/ad_data_out.v

## Vivado project

Everything is in `simplePG.xpr`:

| Fileset | Contents |
|---|---|
| Design sources | `system.bd` (Zynq PS: 100 MHz `pl_clk0`, DDR disabled, + `simple_pg_output`), top `system_wrapper`. Also `rtl/` and the ADI source. |
| Constraints | `constraints/ultra96v2_pins.xdc`: `pulse_out` on N5 (J4 pin 8), LVCMOS12. |
| Simulation | `sim/tb_simple_pg_output.sv` (top, Stage 3) and `sim/tb_simple_pg_pwm.sv` (Stage 1). |

The block design was created by `scripts/setup_project.tcl`. It only needs to be run again if the block design is lost. Close the project in the GUI before running it.

### What to commit

Commit `simplePG.xpr`, `simplePG.srcs/` (`.bd`, `.bda`, `.xci`, `system_wrapper.v`), `rtl/`, `sim/`, `constraints/`, `scripts/`, `third_party/`. Vivado regenerates `simplePG.gen/`, `.runs/`, `.cache/`, `.sim/`, `.hw/` and `.ip_user_files/`, and these are ignored by the repository `.gitignore`. After a fresh clone, Vivado regenerates the block design outputs the first time you run synthesis.

## Stage 3: reproduce

Design: `rtl/simple_pg_output.v` (PWM → `ODDRE1` with D1 = D2 = pulse → `OBUF` → pin N5).

### Simulation

1. Open `simplePG.xpr`. The simulation top is `tb_simple_pg_output`. The run time is set to 20 µs.
2. **Run Simulation → Run Behavioral Simulation.**
3. Add `dut/pulse`, `dut/pulse_ddr`, `pulse_out`, `clk` and `pl_resetn` to the waveform. Click **Restart**, then **Run All**, then **Zoom Fit**.

The Tcl console should print `PASS: all Stage 3 checks`. The testbench checks:

- The output is low after power-up.
- PWM register → pin latency is one clock cycle. The model reports 10.100 ns: 10 ns of register latency plus 0.1 ns of model clock-to-out delay.
- Three pulses each have 50 ns high time and a 1,000 ns period.
- Asserting reset in the middle of a high pulse forces the pin low without waiting for a clock edge.
- Pulses are correct again after reset is released.

To run the Stage 1 testbench instead, right-click `tb_simple_pg_pwm` in **Simulation Sources** and choose **Set as Top**.

### Bitstream

Click **Generate Bitstream**. The results are:

- Bitstream: `simplePG.runs/impl_1/system_wrapper.bit`.
- PS initialization script for JTAG programming: `simplePG.gen/sources_1/bd/system/ip/system_ps_0/psu_init.tcl`.

To check placement, use **Open Implemented Design**. Search for `output_register`, which should be `OSERDESE3` at `BITSLICE_RX_TX_X0Y67`, and `output_buffer`, which should be at `IOB_X2Y67` (pin N5).

### Hardware check (when the board is available)

The expected scope result is the same as in Stage 2: a 1 MHz pulse train with 50 ns pulses on J4 pin 8, with ground on J4 pin 12. The added 10 ns latency cannot be seen on a single channel, because there is no reference edge to compare against. It becomes measurable in Stage 5.
