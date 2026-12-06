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

### ODELAYE3: the programmable output delay

#### What it is

`ODELAYE3` is a delay line in the same I/O bitslice as `ODDRE1`. The signal passes through a chain of small delay elements called **taps**. The tap setting selects how many of them the signal goes through. On UltraScale+ there are **512 taps**, so the setting is 9 bits (0 to 511).

```text
  ODDRE1.Q ──► ODATAIN ─► [tap][tap][tap] ... [tap] ─► DATAOUT ──► OBUF ──► pin
                              ▲ number of taps used = CNTVALUE
  CLK, LOAD, CE, INC, CNTVALUEIN ──► tap control ──► CNTVALUEOUT
```

A tap is a physical circuit element, so its delay depends on the silicon, voltage and temperature. The delay per tap on this board is not known yet. Stage 7 measures it. The Vivado simulation model uses fixed made-up values (see "Simulation model" below). They only make the simulation plausible and say nothing about the hardware.

#### Ports

| Port | Width | Meaning | This design |
|---|---|---|---|
| `ODATAIN` | 1 | Data input. It must come from OLOGIC (`ODDRE1`/`OSERDESE3`). | `pulse_ddr` |
| `DATAOUT` | 1 | Delayed data, goes to the `OBUF`. | `pulse_delayed` |
| `CLK` | 1 | Clock for the tap control inputs (`LOAD`, `CE`, `INC`). | `clk100` |
| `CNTVALUEIN` | 9 | Tap value to load when `LOAD` is high. | `TAPS` (20), unused while `LOAD = 0` |
| `CNTVALUEOUT` | 9 | Current tap value (readback). | `applied_taps` |
| `LOAD` | 1 | In VAR_LOAD: load `CNTVALUEIN` on the next `CLK` edge. | `0` |
| `CE`, `INC` | 1 each | In VARIABLE / VAR_LOAD: with `CE = 1`, step the tap value by +1 (`INC = 1`) or −1 (`INC = 0`) on each `CLK` edge. | `0` |
| `EN_VTC` | 1 | Enable automatic voltage/temperature compensation. | `0` |
| `RST` | 1 | Asynchronous reset to the `DELAY_VALUE` attribute. | `0` (as in ADI) |
| `CASC_IN`, `CASC_RETURN`, `CASC_OUT` | 1 each | Chain two delay lines for a longer delay. Not used (`CASCADE = "NONE"`). | `0` / open |

#### COUNT mode vs TIME mode (`DELAY_FORMAT`)

- **COUNT:** `DELAY_VALUE` and `CNTVALUEIN/OUT` are tap counts. The delay in picoseconds is whatever those taps happen to give on this chip at this voltage and temperature. No calibration takes place.
- **TIME:** `DELAY_VALUE` is a delay in picoseconds. The chip calibrates the taps internally so that the delay matches that value, and keeps it matched over voltage and temperature. This needs an `IDELAYCTRL` with a reference clock and `EN_VTC = 1`.

This project uses COUNT because the goal is to measure the raw taps, not to trust a calibrated value.

#### FIXED, VARIABLE and VAR_LOAD (`DELAY_TYPE`)

| Type | How the tap value can change |
|---|---|
| `FIXED` | Never. It is always `DELAY_VALUE`. |
| `VARIABLE` | Step by ±1 tap with `CE`/`INC`. |
| `VAR_LOAD` | Step with `CE`/`INC`, **or** jump to any value with `LOAD` + `CNTVALUEIN`. |

In the Vivado 2020.2 model, the `{LOAD, CE, INC}` combinations in VAR_LOAD are: `010` = −1 tap, `011` = +1 tap, `10x` = load `CNTVALUEIN`. Stepping wraps around between 0 and 511. All of these are ignored while `EN_VTC = 1`. This design uses VAR_LOAD so that Stage 6 can load new values without changing the primitive.

`UPDATE_MODE = "ASYNC"` means a new tap value is applied as soon as it is loaded, without waiting for a data edge. If a pulse edge is passing through the delay line at that moment, that edge can come out wrong. Stage 6 has to deal with this.

#### EN_VTC and IDELAYCTRL

- `EN_VTC = 1` lets the chip adjust the taps automatically to compensate for voltage and temperature drift. That is only meaningful in TIME mode. While `EN_VTC = 1`, the model ignores `LOAD`/`CE`/`INC`.
- In COUNT mode `EN_VTC` is held at `0`, and **no `IDELAYCTRL` is used**. This follows ADI's notes in `ad_data_out.v`, which cite UG571. The Stage 4 build has zero `IDELAYCTRL` cells and zero DRC violations.
- `REFCLK_FREQUENCY` describes the IDELAYCTRL reference clock and has no effect in COUNT mode. It is set to `300.0`, as ADI's notes require. ADI's parameter default of `200` would be rejected by the Vivado 2020.2 UltraScale+ simulation model, whose legal range is 300 to 2667.

#### Fixed delay vs programmable delay

The total pin delay is a fixed part plus a programmable part:

```text
clock edge ─► ODDRE1 ─► ODELAYE3 intrinsic delay + (taps × delay per tap) ─► OBUF ─► pad
              └──────────────── fixed, unknown ─────┘  └── programmable ──┘
```

Even with 0 taps, the signal still passes through the delay line and the buffers. **Zero taps does not mean zero delay.** That is why Stage 5 uses two identical outputs and only measures the *difference* between them.

#### Programming and reset in this stage

- The tap value is fixed at `DELAY_VALUE = TAPS = 20`. The ODELAYE3 starts with this value when the FPGA is configured, so no `LOAD` is needed. ADI uses `DELAY_VALUE = 0` and loads the value later through `up_dld`/`up_dwdata`. This design changes the value to avoid adding LOAD logic before Stage 6.
- `RST` is tied to 0, as in ADI. The design reset only affects the PWM and `ODDRE1`, so it never changes the tap value.
- In the model, any reset blocks the tap control logic for 3 `CLK` edges after `RST` is released. In this design `RST` never rises, so that doesn't matter yet.

#### Simulation model

The Vivado 2020.2 model (`unisims/ODELAYE3.v`, `SIM_DEVICE = "ULTRASCALE_PLUS"`) computes the delay as

```text
delay_ps = taps[2:0] × 4 + taps[8:3] × 32 + {60 + 32}(INTRINSIC_FINE + INTRINSIC_MEDIUM) + 32 (ODATAIN) + 20 (DATAOUT)
```

- For 20 taps that gives 80 + 144 = **224 ps**. The simulation shows exactly that value. These are model constants, not hardware values.
- taps[2:0] remainder after dividing by 8
- taps[8:3] number of complete groups of 8, which is taps / 8 rounded down. 8 taps grouped in 1, thus * 32 ps

#### How Vivado implements it

The Stage 4 build places all three output cells at the same I/O site of pin N5:

```text
output_register → OSERDESE3 at BITSLICE_RX_TX_X0Y67 (OSERDES BEL)
output_delay    → ODELAYE3  at BITSLICE_RX_TX_X0Y67 (ODELAY BEL)
output_buffer   → OBUF      at IOB_X2Y67            (pin N5)
```

This confirms that the path ODDRE1 → ODELAYE3 → OBUF is legal on this device and uses the dedicated I/O delay of pin N5.

#### Relation to the ADI source

The `output_delay` instance uses the same primitive, the same parameter values and the same tie-offs as the UltraScale+ branch of ADI's `ad_data_out.v` (`i_tx_data_odelay`). The differences are listed in the comment above the instance in `rtl/simple_pg_output.v`: `DELAY_VALUE`, `REFCLK_FREQUENCY`, `CLK` source, and `EN_VTC` tied directly to 0. ADI's interface is 5 bits (`up_dwdata[4:0]`), connected to the 9-bit `CNTVALUEIN`, so ADI can only reach taps 0 to 31. Stage 8 looks at the full 9 bits.

Not verified: I could not open AMD's UG571 or UG974 online (the pages need JavaScript). The statements above come from ADI's comments, the Vivado 2020.2 simulation model and instantiation template, and the Stage 4 build. Check them against UG571, chapter "IDELAYE3/ODELAYE3", when you have the PDF.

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

## Stage 4: reproduce

Design: `rtl/simple_pg_output.v` (PWM → `ODDRE1` with D1 = D2 = pulse → `ODELAYE3` at 20 taps → `OBUF` → pin N5).

### Simulation

1. Open `simplePG.xpr`. The simulation top is `tb_simple_pg_output`. The run time is set to 20 µs.
2. **Run Simulation → Run Behavioral Simulation.**
3. Add `dut/pulse`, `dut/pulse_ddr`, `dut/pulse_delayed`, `dut/applied_taps`, `pulse_out`, `clk` and `pl_resetn` to the waveform. Click **Restart**, then **Run All**, then **Zoom Fit**. To see the 224 ps shift, zoom in on a rising edge of `pulse_ddr` and `pulse_delayed`.

The Tcl console should print `PASS: all Stage 4 checks`. The testbench checks:

- The output is low after power-up.
- PWM register → pin latency is one clock cycle plus model delays. It reports 10.324 ns: 10 ns of register latency, 0.1 ns from the ODDRE1 model and 0.224 ns from the ODELAYE3 model.
- `CNTVALUEOUT` reads 20, and the ODDRE1 → pin delay is 0.224 ns, matching the model formula.
- Three pulses each have 50 ns high time and a 1,000 ns period.
- Asserting reset in the middle of a high pulse forces the pin low without waiting for a clock edge.
- Pulses are correct again after reset is released.

To run the Stage 1 testbench instead, right-click `tb_simple_pg_pwm` in **Simulation Sources** and choose **Set as Top**.

### Bitstream

Vivado marks the `output_path` block as out of date after `simple_pg_output.v` changes. Accept **Refresh Changed Modules** (or run `update_module_reference [get_ips system_output_path_0]`), then click **Generate Bitstream**. The results are:

- Bitstream: `simplePG.runs/impl_1/system_wrapper.bit`.
- PS initialization script for JTAG programming: `simplePG.gen/sources_1/bd/system/ip/system_ps_0/psu_init.tcl`.

To check placement, use **Open Implemented Design**. Search for `output_register` (`OSERDESE3`), `output_delay` (`ODELAYE3`) and `output_buffer` (`OBUF`). The first two should be at `BITSLICE_RX_TX_X0Y67` and the third at `IOB_X2Y67` (pin N5). In the cell properties of `output_delay`, check `DELAY_FORMAT = COUNT`, `DELAY_TYPE = VAR_LOAD`, `DELAY_VALUE = 20` and `UPDATE_MODE = ASYNC`.

`report_methodology` gives one warning, TIMING-18 (no output delay on `pulse_out`). This is expected. The pin is not timed against an external device, and the measurement compares two pins relative to each other.

### Hardware check (when the board is available)

The expected scope result is again a 1 MHz pulse train with 50 ns pulses on J4 pin 8, with ground on J4 pin 12. The extra delay from 20 taps is far below what a single channel can show without a reference edge. It becomes measurable in Stage 5.
