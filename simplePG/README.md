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

### Two identical output channels

#### Structure

```text
                        ┌─ ref_channel     (TAPS = 0)  ─ ODDRE1 → ODELAYE3 → OBUF ─► ref_out     N5 / J4-8
clk100 ─► PWM ─ pulse ──┤
                        └─ delayed_channel (TAPS = 20) ─ ODDRE1 → ODELAYE3 → OBUF ─► delayed_out M2 / J4-14
```

`rtl/simple_pg_channel.v` contains one complete output path (the Stage 4 code moved into its own module). `rtl/simple_pg_output.v` instantiates it twice. The two instances share the PWM signal, the clock and the reset, and differ only in `TAPS`. The tap values are module parameters (`REF_TAPS`, `DELAYED_TAPS`). You can change them in the block design: double-click `output_path` and edit the values. No RTL edit is needed.

#### Why two identical paths

The scope can only measure the time between two edges. Each edge has gone through a delay made of:

```text
t_pin = t_clock_to_bitslice + t_ODDRE1 + t_ODELAY_intrinsic + taps × t_tap + t_OBUF + t_PCB + t_probe
```

Only `taps × t_tap` is the quantity of interest. All the other terms are unknown, and some of them are large (nanoseconds) compared with a tap (picoseconds). If both channels use the same primitives with the same settings, the unknown terms are almost the same in both, and they cancel when you subtract:

```text
t_delayed − t_ref = (20 − 0) × t_tap + skew
```

`skew` is the small part that does not cancel: different clock arrival at the two bitslices, different PCB trace lengths to J4, different cables and probes. It is constant, so it can be measured once and subtracted (see below).

If you compared a delayed output with a completely different path, for example a fabric flip-flop driving a pin, the difference would contain the full unknown delays of that other path. That would be nanoseconds of offset that varies between builds.

#### Pin choice

Both pins are in HP bank 65 (1.2 V, LVCMOS12), in the same byte group, `T1L`. They are the P side of two **different** differential pairs, `CSI0_D0` and `CSI0_D1`. Avnet routes each P/N pair as a coupled pair, so using P and N of the same pair would put the two signals right next to each other along the whole trace. J4 pin 12 (ground) lies between pin 8 and pin 14. The source is the Ultra96-V2 Hardware User Guide v1.3, Tables 8 and 25.

#### Fixed skew in Vivado's timing model

`report_datasheet` on the routed design gives the clock-to-pad delay of each pin at the slow and fast process corners:

| Pin | Slow corner (rise) | Fast corner (rise) |
|---|---:|---:|
| `ref_out` (0 taps) | 4.025 ns | 1.643 ns |
| `delayed_out` (20 taps) | 4.112 ns | 1.693 ns |
| Difference | 87 ps | 50 ps |

These numbers are Vivado's worst-case model of the FPGA only, without the PCB. It is not clear from the report how much of the difference is tap delay and how much is clock skew between the two bitslices. They show that the skew inside the FPGA is in the tens of picoseconds, the same order as the delay being measured. That is why the skew has to be measured, not assumed.

#### How to measure

Connect CH1 to J4 pin 8 (`ref_out`) and CH2 to J4 pin 14 (`delayed_out`), with probe grounds on J4 pin 12 or 6. Use the same probe model and cable length on both channels. Trigger on the CH1 rising edge.

| Quantity | Measurement |
|---|---|
| Relative rising-edge delay | Time from CH1 rising edge to CH2 rising edge, both at 50 % of the swing (0.6 V for LVCMOS12). Use the scope's *delay* or *skew* measurement with statistics on, and many acquisitions. |
| Relative falling-edge delay | The same, between the falling edges. The rising and falling values can differ, because the output driver pulls up and pulls down through different transistors. |
| Pulse width | CH1 and CH2 *positive width* at 50 %. Both should be 50 ns. A difference between them equals (falling delay − rising delay). |
| Fixed channel-to-channel skew | Rebuild with `DELAYED_TAPS = 0` (both channels at 0 taps) and measure the rising-edge delay again. This value is the skew. Also swap the two probes between the channels and repeat: the true skew stays the same, and any change comes from the probes and cables. |

Then: tap delay contribution = (delay measured at 20 taps) − (skew measured at 0/0 taps). **Do not assume that 0 taps means 0 delay, or that the two channels are equal at 0 taps.**

A single measurement of an 80 ps-scale difference is limited by the scope's sample rate, bandwidth and jitter. Use averaging and the standard deviation of many measurements. The procedure is worked out in Stage 7.

#### Simulation

In the Vivado 2020.2 model, the result is exact: 144 ps (0 taps) and 224 ps (20 taps) from ODDRE1 to pin, so the relative rising and falling delays are both **80 ps** and the skew is 0. The model doesn't simulate clock skew, PCB traces or a different delay for rising and falling edges. The hardware will differ.

### Stage 6A: ODELAYE3 load controller

#### Purpose

In Stage 6 the delayed channel gets a runtime tap setting. Software on the PS (Stage 6C) will write it through AXI GPIO (Stage 6B). Stage 6A builds and simulates the part that actually talks to the ODELAYE3, without any AXI. The interface is the same as the one planned for VIO:

| Signal | Dir | Width | Meaning |
|---|---|---|---|
| `requested_taps` | in | 5 | Target tap value (0 to 31, ADI's 5-bit interface) |
| `load_request` | in | 1 | A 0 → 1 change starts one update |
| `applied_taps` | out | 5 | `CNTVALUEOUT[4:0]` of the delayed ODELAYE3 |
| `reset` | in | 1 | Active-high, synchronous. Stops any update in progress |

Plus the connection to the channel: `pulse` (in), `cntvalueout[8:0]` (in), `load` and `cntvaluein[8:0]` (out).

#### The documented loading procedure (UG571 v1.16, "VAR_LOAD Mode", COUNT)

1. Keep `EN_VTC` Low. In COUNT mode there is no `IDELAYCTRL` and no VT compensation.
2. Read `CNTVALUEOUT` (current value, Org_Val).
3. Check whether an update is needed.
4. Calculate the new value. Move from Org_Val towards the target **by at most 8 taps per load**, "for glitchless transition. Jumps higher than 8 taps might result in the delay line jump causing data to glitch. For outputs the glitch can corrupt the serialization."
5. Put the value on `CNTVALUEIN[8:0]`.
6. Wait at least one clock cycle, then pulse `LOAD` High for **one** clock cycle.
7. For further updates, wait **at least four clock cycles**, and repeat from step 5.

UG571 also says `UPDATE_MODE = ASYNC` updates the delay "independent of the data". It does not wait for a data edge.

The text above is quoted from UG571 v1.16, as saved in the earlier Codex session log. I have not been able to open the PDF directly.

#### What the controller adds on top: the quiet window

With `ASYNC`, the new tap value takes effect at the clock edge that samples `LOAD`. If a pulse edge is inside the delay line at that moment, it could come out at a wrong time. The steps of at most 8 taps are meant to keep the output glitch-free in exactly that case. This design adds a second precaution, because a measurement pulse that is shifted by a few taps by an update would be wrong without any visible glitch:

- The controller detects the falling edge of the PWM `pulse` and counts clock cycles from there (`window_cnt`).
- A step may only start while `window_cnt ≤ WINDOW_CYCLES − 7` (default 64 − 7 = 57). A step takes 7 cycles: CHECK, CNTVALUEIN setup, LOAD, 4 settle cycles. If the update has steps left when the window closes, it continues after the next falling edge.
- The pulse is low for 95 cycles. Every `LOAD` is therefore at least ~30 ns after the last edge and more than 30 cycles before the next rising edge. No edge is ever in the delay line during a change, so every pulse is delayed by exactly one tap value.

The PWM does not need to be paused.

#### State machine

```text
           load_request 0→1
  ┌──────┐ (target ← requested_taps) ┌───────┐ window_open ┌──────┐   ┌──────────┐
  │ IDLE ├──────────────────────────►│ CHECK ├──────────►│ LOAD ├──►│ SETTLE×4 │
  └──────┘◄──────────────────────────┤       │ CNTVALUEIN│ LOAD │   │ LOAD = 0 │
           CNTVALUEOUT == target     └───────┘ ← next    └──────┘   └────┬─────┘
                                          ▲     (≤ 8 taps)                │
                                          └───────────────────────────────┘
```

- **CHECK** reads `cntvalueout` (UG571 steps 2 and 3). If it equals the target, the update is finished. Otherwise, inside the window, it computes the next value (at most 8 taps away) and drives it on `cntvaluein`.
- **LOAD** sets `load` high. `cntvaluein` has then been stable for one cycle (step 6). The ODELAYE3 samples `LOAD` at the next clock edge.
- **SETTLE** sets `load` low and waits 4 cycles (step 7), then returns to CHECK, which reads the new `CNTVALUEOUT`.

Example, 31 → 0 taps: four loads, 31 → 23 → 15 → 7 → 0, each 60 ns apart, all inside one quiet window.

#### Preventing repeated loads

- An update starts only on a **0 → 1 change** of `load_request` (`load_rise = load_request & ~load_request_d`). Holding it high does nothing more, even if `requested_taps` changes meanwhile. To issue another update, write 0 and then 1.
- `target` is captured at the 0 → 1 change, so changing `requested_taps` during an update has no effect on that update.
- During `reset`, `load_request_d` is held at 1. A `load_request` that is still high when reset is released is therefore not treated as a new request.
- A request equal to the current value issues no `LOAD` (UG571 step 3).

#### Reset

`reset` returns the controller to IDLE with `load = 0`. It does **not** touch the ODELAYE3: its `RST` stays tied to 0, as in ADI, so the delay line keeps the tap value it has. If reset interrupts a multi-step update, the delay stays at the last loaded step. `applied_taps` always shows the true value.

#### Assumptions

- All inputs are synchronous to `clk`. In Stage 6B, AXI GPIO runs on the same 100 MHz clock, so no synchronizers are needed.
- PWM low time > `WINDOW_CYCLES` + 2 cycles. This is true for period 100 and width 5. If the PWM settings change later, `WINDOW_CYCLES` must be checked.

#### Status

In Stage 6A the controller was not connected yet. Stage 6B connects it (see below). The only change to the existing datapath is that `simple_pg_channel` now has `load` and `cntvaluein` ports instead of internal constants. The Stage 5 testbench still passes unchanged.

### Stage 6B: AXI GPIO integration

#### Purpose

The Zynq PS gets read and write access to the 6A load controller, so that software (Stage 6C) can set and read the tap value of the delayed channel. The PWM and both output datapaths are unchanged. The only RTL change is in `simple_pg_output.v`: it instantiates `simple_pg_load_ctrl` and connects it to `delayed_channel`, and it gets the four control ports.

#### Block diagram

```text
 Zynq PS (ps)                               PL, everything on pl_clk0 = 100 MHz
 ┌────────────────┐ AXI4 32-bit ┌──────────────────┐ AXI4-Lite ┌──────────────┐ ch1 [6:0] ┌─ gpio_requested_taps [4:0] ─► requested_taps
 │ M_AXI_HPM0_FPD ├────────────►│ ps8_0_axi_periph ├──────────►│ axi_gpio_0   ├──────────►├─ gpio_load_request   [5]   ─► load_request
 │                │             │ AXI Interconnect │           │              │           └─ gpio_reset          [6]   ─► reset
 │ pl_clk0 ───────┼──► all clocks                  │           │              │ ch2 [4:0]                                     │
 │ pl_resetn0 ──┐ │             └────────▲─────────┘           └──────▲───────┘◄──────────────────────────────── applied_taps ┤
 └──────────────┼─┘                      │ interconnect_aresetn       │ peripheral_aresetn              output_path (simple_pg_output)
                └──► rst_ps8_0_100M (Processor System Reset) ─────────┘                                   ref_out ─► N5, delayed_out ─► M2
                └──────────────────────────────────────────────────────────────────────────────────► output_path/pl_resetn
```

#### New Vivado IP blocks

| Cell | IP | What it does here |
|---|---|---|
| `ps` (changed) | Zynq UltraScale+ MPSoC | `PSU__USE__M_AXI_GP0 = 1` turns on **M_AXI_HPM0_FPD**, an AXI4 master port from the PS (the Cortex-A53 cores) into the PL. `PSU__MAXIGP0__DATA_WIDTH = 32` sets its data bus to 32 bits, the width of the GPIO registers. Its clock input `maxihpm0_fpd_aclk` is driven by `pl_clk0`. |
| `ps8_0_axi_periph` | AXI Interconnect v2.1 (`NUM_MI = 1`) | Connects one AXI master to one slave. The PS port speaks full AXI4 (bursts, IDs, 16-bit USER signals). AXI GPIO only speaks AXI4-Lite (single 32-bit transfers). The interconnect inserts a protocol converter (`s00_couplers/auto_pc`) between them. It also decodes the address. |
| `rst_ps8_0_100M` | Processor System Reset v5.0 | Takes the PS reset output `pl_resetn0`, synchronizes it to `pl_clk0`, and produces the resets in the order the AXI blocks expect: `interconnect_aresetn` for the interconnect core and `peripheral_aresetn` for the interconnect ports and AXI GPIO. All are active-low. |
| `axi_gpio_0` | AXI GPIO v2.0 | An AXI4-Lite slave with two 32-bit-wide general-purpose I/O channels. Settings: `C_IS_DUAL = 1`. Channel 1: `C_ALL_OUTPUTS = 1`, `C_GPIO_WIDTH = 7`, `C_DOUT_DEFAULT = 0`. Channel 2: `C_ALL_INPUTS_2 = 1`, `C_GPIO2_WIDTH = 5`. No interrupt. |
| `gpio_requested_taps`, `gpio_load_request`, `gpio_reset` | Slice v1.0 | Each selects some bits of the 7-bit `gpio_io_o` bus: `[4:0]`, `[5]` and `[6]`. Pure wiring, no logic. |

#### AXI interface in short

AXI4-Lite has five independent channels, each with a `VALID`/`READY` handshake: a transfer happens on a clock edge where both are high.

| Channel | Direction | Carries |
|---|---|---|
| Write address (AW) | master → slave | `AWADDR` |
| Write data (W) | master → slave | `WDATA[31:0]`, `WSTRB[3:0]` (byte enables) |
| Write response (B) | slave → master | `BRESP` (`00` = OKAY) |
| Read address (AR) | master → slave | `ARADDR` |
| Read data (R) | slave → master | `RDATA[31:0]`, `RRESP` |

A CPU store to `0xA000_0000` becomes one AW + W transfer and one B response. A load becomes one AR transfer and one R response. Software sees ordinary memory reads and writes; the AXI handshakes are done by hardware.

#### Address map

| Master address space | Slave | Base | Range | High |
|---|---|---|---|---|
| `ps/Data` | `axi_gpio_0/S_AXI/Reg` | `0xA000_0000` | 64 KB | `0xA000_FFFF` |

`0xA000_0000` is the start of the M_AXI_HPM0_FPD address window on Zynq UltraScale+ (the Vivado PS model also routes `0xA…` addresses to HPM0_FPD). See it in Vivado under **Window → Address Editor**.

#### GPIO register layout

| Address | Register | Access | Bits |
|---|---|---|---|
| `0xA000_0000` | `GPIO_DATA` (channel 1) | read/write | `[4:0]` requested_taps, `[5]` load_request, `[6]` reset, `[31:7]` unused (0) |
| `0xA000_0004` | `GPIO_TRI` (channel 1) | — | Direction. Fixed to output by `C_ALL_OUTPUTS = 1` |
| `0xA000_0008` | `GPIO2_DATA` (channel 2) | read | `[4:0]` applied_taps, `[31:5]` = 0 |
| `0xA000_000C` | `GPIO2_TRI` (channel 2) | — | Fixed to input by `C_ALL_INPUTS_2 = 1` |
| `0xA000_011C`, `_0120`, `_0128` | interrupt registers | — | unused (no interrupt) |

```text
GPIO_DATA  0xA000_0000          GPIO2_DATA 0xA000_0008
 bit  6      5            4..0   bit  4..0
     reset  load_request  taps        applied_taps
```

#### Clock and reset

- **One clock domain.** `pl_clk0` (100 MHz) drives `maxihpm0_fpd_aclk`, all interconnect clocks, `axi_gpio_0/s_axi_aclk` and `output_path/clk100`. The GPIO output register changes on the same clock edges the load controller uses, so the 6A requirement "all inputs synchronous to clk" holds without synchronizers. The build shows that AXI GPIO still passes its channel 2 inputs through its own synchronizer registers, so a read of `GPIO2_DATA` lags `CNTVALUEOUT` by a few cycles. That does not matter for polling.
- **AXI reset.** `pl_resetn0` → `rst_ps8_0_100M` → `interconnect_aresetn` and `peripheral_aresetn`.
- **Datapath reset.** `output_path/pl_resetn` stays on `pl_resetn0`, as in Stage 5.
- **Power-up value.** During reset, AXI GPIO drives `C_DOUT_DEFAULT = 0` on channel 1: `reset` = 0, `load_request` = 0, `requested_taps` = 0. Nothing is loaded until software writes. The delayed channel starts at 20 taps (`DELAY_VALUE`).
- **GPIO reset bit.** Resets only the load controller. It stops an update in progress and leaves the delay line and the pulses alone. The load controller is also held in reset while the PL reset is active.

#### The software update sequence

1. Write `taps` to `GPIO_DATA` (load_request = 0).
2. Write `taps | (1 << 5)` (load_request 0 → 1: one update starts).
3. Read `GPIO2_DATA` until it equals `taps`.
4. Write `taps` again (load_request back to 0).

All safety rules stay in the 6A hardware (steps of at most 8 taps, the LOAD timing, the quiet window, one update per 0 → 1). Software cannot bypass them, because it has no direct access to `LOAD` or `CNTVALUEIN`.

#### Expected warnings

- `[BD 41-237] Bus Interface property ARUSER_WIDTH/AWUSER_WIDTH does not match`: the PS port has 16-bit USER signals and the protocol converter has none. AXI GPIO does not use USER signals.
- `[BD 41-1306] The connection to interface pin ... gpio_io_o / gpio2_io_i is being overridden`: the GPIO pins are connected individually (to the Slices and `applied_taps`) instead of as a board interface. Intended.
- `[Coretcl 2-1280] The upgrade of 'system_output_path_0' has identified issues`: printed when `update_module_reference` adds the new ports. Intended.

### Stage 6C: software control (bare metal)

#### Purpose

A minimal C program on Cortex-A53 #0 sets and reads the delayed channel's tap count through the AXI GPIO registers from Stage 6B. It runs without an operating system, from on-chip memory (OCM), so DDR can stay disabled.

| File | Content |
|---|---|
| `sw/src/simple_pg_taps.h`, `.c` | `spg_set_taps(n)`, `spg_get_taps()`, `spg_reset_ctrl()`: the register access |
| `sw/src/main.c` | Console on UART1: `g` (get), `s <n>` (set), `r` (reset the load controller) |
| `scripts/export_xsa.tcl` | Vivado: write `sw/system_wrapper.xsa` (hardware description + bitstream) |
| `scripts/create_sw.tcl` | XSCT: create the Vitis platform and application from the `.xsa`, build the `.elf` |
| `scripts/run_sw.tcl` | XSCT: program the board over JTAG and start the `.elf` |

`sw/workspace/` and `sw/*.xsa` are generated and ignored by git.

#### How the PS reaches the registers (memory-mapped I/O)

The AXI GPIO registers have physical addresses, like memory. A load or store instruction to one of these addresses becomes an AXI transaction:

```text
C: Xil_Out32(0xA0000000, 0x3F)
 → A53 store instruction (str w1, [x0], x0 = 0xA000_0000)
 → MMU: 0x8000_0000–0xBFFF_FFFF is marked "Device" (not cached, not reordered)
 → PS interconnect: 0xA000_0000 lies in the M_AXI_HPM0_FPD window
 → AXI write on M_AXI_HPM0_FPD → AXI Interconnect → AXI GPIO GPIO_DATA
```

- `Xil_Out32` / `Xil_In32` (BSP, `xil_io.h`) are 32-bit `volatile` accesses. `volatile` stops the compiler from removing or merging the accesses, so each call is exactly one AXI write or read. The disassembly of `spg_set_taps` shows three stores and one load per poll to `0xA000_0000` / `0xA000_0008`.
- The BSP's MMU table (`translation_table.S`) marks the 1 GB "lower PL" region as **Device** memory. Device accesses bypass the cache and stay in program order. A cached access could hold a write in the cache or return a stale read.
- The base address comes from `xparameters.h` (`XPAR_AXI_GPIO_0_BASEADDR = 0xA0000000`), which Vitis generates from the `.xsa`. If the Address Editor changes, the program follows after rebuilding the platform.
- A store completes only after the AXI write response (B channel). So when `Xil_Out32` returns, `GPIO_DATA` has been written (see the 6B AXI notes).

#### The software sequence = the 6B testbench sequence

`spg_set_taps(n)`:

1. `GPIO_DATA ← n` (load_request = 0)
2. `GPIO_DATA ← n | 1 << 5` (load_request 0 → 1: one update)
3. read `GPIO2_DATA` until `[4:0] == n` (limit 100 000 reads, otherwise return −2)
4. `GPIO_DATA ← n` (load_request back to 0)

This is the same sequence as `set_taps` in `sim/tb_system_axi.sv`, which runs it through the real AXI GPIO and load controller in simulation and checks every resulting `LOAD`. Software cannot break the 6A rules, because it has no access to `LOAD` or `CNTVALUEIN`. It can only request a target value. A second update needs another 0 → 1 of bit 5, which step 4 prepares.

First hardware run (2026-12-11): `run_sw.tcl` configured the PL, initialized the PS and started the program on Cortex-A53 #0. A JTAG read of `GPIO2_DATA` (`0xA000_0008`) returned 20 (`DELAY_VALUE`), through the real PS → HPM0_FPD → AXI Interconnect → AXI GPIO path. Console commands (`s <n>`) and the scope measurement have not been recorded yet.

#### Bare-metal requirements

- **Vitis 2020.2** (same version as Vivado): compiler (`aarch64-none-elf-gcc`), standalone BSP, XSCT.
- **Hardware export** (`.xsa`) with the bitstream, from the same build that goes on the board.
- **Memory:** DDR is disabled, so `create_sw.tcl` changes the linker script to put everything in OCM (`0xFFFC_0000`, 256 KB), with 8 KB stack and 8 KB heap. The ELF is about 150 KB. The BSP prints two warnings that there is no DDR. That is expected.
- **Console:** UART1 (MIO 0–1, 115200 baud) is the Ultra96-V2 debug UART. The BSP is configured with `stdin`/`stdout = psu_uart_1`.
- **Start-up:** over JTAG, XSCT must configure the PL (`fpga`), initialize the PS (`psu_init`: clocks including `pl_clk0`, MIO, UART), remove the PS–PL isolation, and release `pl_resetn0` (`psu_ps_pl_reset_config`), then load and run the ELF. `scripts/run_sw.tcl` does these steps. Booting from SD card would need a First Stage Boot Loader (FSBL) and a boot image instead; not done here.
- **No driver, no device tree.** In bare metal the program owns the hardware and accesses the physical address directly.

#### Linux requirements (for later automation, not implemented)

To control the taps from Python on Linux:

- **DDR must be enabled** in the PS (`PSU__DDRC__ENABLE = 1`) and the Stage 2 board-preset DDR warning resolved. Linux runs from DDR.
- **A Linux image** for this hardware: PetaLinux 2020.2 built from the `.xsa` (Linux host or WSL), or a PYNQ / Avnet image that loads this bitstream.
- **Register access**, one of:
  - `/dev/mem` + `mmap` of `0xA000_0000` (64 KB) as root. No driver or device tree needed, but no protection. In Python: `mmap.mmap(fd, 0x10000, offset=0xA0000000)` and 32-bit `struct` reads/writes.
  - **UIO** (`generic-uio`): a device-tree node for `axi_gpio_0` with `compatible = "generic-uio"`, then `mmap` of `/dev/uioN` without root-wide memory access.
  - The Linux GPIO driver (`gpio-xilinx`) would treat the bits as individual GPIO lines. It works, but it hides the register layout and makes the two-write sequence slower. Not recommended here.
- The program logic is the same four steps.

## Vivado project

Everything is in `simplePG.xpr`:

| Fileset | Contents |
|---|---|
| Design sources | `system.bd`: Zynq PS (100 MHz `pl_clk0`, DDR disabled, `M_AXI_HPM0_FPD` 32-bit), AXI Interconnect, Processor System Reset, AXI GPIO, three Slices, and `simple_pg_output`. Top `system_wrapper`. Also `rtl/` and the ADI source. |
| Constraints | `constraints/ultra96v2_pins.xdc`: `ref_out` on N5 (J4 pin 8), `delayed_out` on M2 (J4 pin 14), both LVCMOS12. |
| Simulation | `sim/tb_simple_pg_output.sv` (top, Stages 5 and 6B, RTL), `sim/tb_system_axi.sv` (Stage 6B, whole block design with AXI), `sim/tb_simple_pg_load_ctrl.sv` (Stage 6A), `sim/tb_simple_pg_pwm.sv` (Stage 1). Run time 60 µs. |

The block design was created by `scripts/setup_project.tcl`. Run it again when the ports of `simple_pg_output` change (Stages 5 and 6B) or if the block design is lost. It is safe to run more than once. Close the project in the GUI before running it:

```powershell
cd simplePG
& "C:/Xilinx/Vivado/2020.2/bin/vivado.bat" -mode batch -source scripts/setup_project.tcl
```

### What to commit

Commit `simplePG.xpr`, `simplePG.srcs/`, `sw/src/` (`.bd`, `.bda`, `.xci`, `system_wrapper.v`), `rtl/`, `sim/`, `constraints/`, `scripts/`, `third_party/`. Vivado regenerates `simplePG.gen/`, `.runs/`, `.cache/`, `.sim/`, `.hw/` and `.ip_user_files/`, and these are ignored by the repository `.gitignore`. After a fresh clone, Vivado regenerates the block design outputs the first time you run synthesis.

## Stage 6C: reproduce

### Build the software

1. In Vivado, run **Generate Bitstream** (Stage 6B design).
2. In the Vivado Tcl Console, with the project open:
   ```tcl
   source C:/Users/chen2/OneDrive/Desktop/EPFL/MA3/BlackHole/simplePG/scripts/export_xsa.tcl
   ```
   This writes `sw/system_wrapper.xsa`.
3. In PowerShell, in the `simplePG` folder:
   ```powershell
   & "C:\Xilinx\Vitis\2020.2\bin\xsct.bat" scripts/create_sw.tcl
   ```
   Expected: `ELF: .../sw/workspace/simple_pg_taps/Debug/simple_pg_taps.elf`. Messages "Error in deleting the directory ... xzdma.h" can appear (Windows file lock during BSP regeneration); they were harmless in my builds. The two "There's no DDR" warnings are expected.
4. Optional: open `sw/workspace` in the Vitis GUI (**File → Switch Workspace**) to edit and rebuild.

### Run on the board

1. Put the board in JTAG boot mode (boot mode switch, or the XSCT override `mwr -force 0xFF5E0200 0x0100` followed by `rst -system`). Check with `mrd -force 0xFF5E0200`: bits [3:0] must be 0. In SD mode the Avnet Linux boots instead. Connect the Avnet USB-to-JTAG/UART pod. Open one serial terminal on the pod's UART (COM12 on this PC; channel B of the FTDI device) at 115200 8N1, flow control None.
2. ```powershell
   & "C:\Xilinx\Vitis\2020.2\bin\xsct.bat" scripts/run_sw.tcl
   ```
3. In the terminal:
   ```text
   applied_taps = 20
   > s 31
   ok, applied_taps = 31
   > g
   applied_taps = 31
   ```
   Watch CH1 (J4-8) and CH2 (J4-14): the CH1 → CH2 delay changes when the tap count changes.

## Stage 6B: reproduce

### Update the project

Close the project in the GUI and run `scripts/setup_project.tcl` once (see "Vivado project"). It enables `M_AXI_HPM0_FPD`, adds the AXI blocks and Slices, connects them, sets the address, adds `tb_system_axi.sv`, and regenerates `system_wrapper.v`. Then open `simplePG.xpr` and look at the block design and **Address Editor**.

### Simulation

Two testbenches:

1. **`tb_simple_pg_output`** (default top, RTL only, fast). It models AXI GPIO as a 7-bit register and checks the Stage 5 behavior plus the software sequence: 20 → 5 → 31 → 0 → 12 → 12 taps, the relative delay after each update, and the GPIO reset bit stopping an update (12 → 31 interrupted at 20). Expected: `PASS: all Stage 5 and 6B checks`.
2. **`tb_system_axi`** (whole block design). Right-click it in **Simulation Sources** → **Set as Top**, then **Run Behavioral Simulation** and **Run All**. The PS is replaced by Vivado's Zynq UltraScale+ VIP, which issues real AXI writes and reads on `M_AXI_HPM0_FPD`. It checks:
   - after reset, `GPIO2_DATA` reads 20 and the relative delay is 80 ps,
   - `set_taps(31)`, `set_taps(0)`, `set_taps(17)` through AXI: 9 loads in total, each while the pulses are low and at most 8 taps; relative delay 124 / 0 / 68 ps afterwards,
   - writing a new value while `load_request` stays high does nothing,
   - the GPIO reset bit keeps `applied_taps` and the pulses.

   Expected: `PASS: all Stage 6B AXI checks`. The test ends at about 14.5 µs, and a timeout guard calls `$finish` again at 40 µs. Don't click **Run All** a second time after that: the PS model's clocks never stop, so the simulator runs forever. If it happens, press **Break**. Interesting signals: `dut/system_i/axi_gpio_0/s_axi_*`, `.../gpio_io_o`, `.../gpio2_io_i`, `dut/system_i/output_path/inst/load_ctrl/*`, `ref_out`, `delayed_out`.

### Bitstream

**Generate Bitstream**. Results as before: `simplePG.runs/impl_1/system_wrapper.bit` and `simplePG.gen/sources_1/bd/system/ip/system_ps_0/psu_init.tcl`. Timing should be met; both channels stay at `BITSLICE_RX_TX_X0Y67` (N5, 0 taps) and `X0Y69` (M2, `DELAY_VALUE` 20).

### Hardware check without software (when the board is available)

Not tested yet. This uses XSCT (installed with Vitis/SDK 2020.2) over the Ultra96 JTAG adapter to access the GPIO registers directly. The PS must be initialized first, because `pl_clk0` and `pl_resetn0` come from the PS. Check that the boot mode switch is set to JTAG (Ultra96-V2 Hardware User Guide, boot mode section).

```tcl
connect
targets -set -nocase -filter {name =~ "*PSU*"}
rst -system
after 1000
fpga -file simplePG.runs/impl_1/system_wrapper.bit
source simplePG.gen/sources_1/bd/system/ip/system_ps_0/psu_init.tcl
psu_init
after 1000
psu_ps_pl_isolation_removal
psu_ps_pl_reset_config
targets -set -nocase -filter {name =~ "*Cortex-A53 #0*"}
rst -processor
mrd 0xA0000008              ;# applied_taps, expect 0x14 (20)
mwr 0xA0000000 0x1F         ;# requested_taps = 31, load_request = 0
mwr 0xA0000000 0x3F         ;# load_request 0 -> 1
mrd 0xA0000008              ;# expect 0x1F
mwr 0xA0000000 0x1F         ;# load_request back to 0
```

Watch CH1 (J4-8) and CH2 (J4-14) while doing this: the CH1 → CH2 delay should change when `applied_taps` changes.

## Stage 6A: reproduce

Files: `rtl/simple_pg_load_ctrl.v` (new), `sim/tb_simple_pg_load_ctrl.sv` (new), and `rtl/simple_pg_channel.v` (`load`/`cntvaluein` ports).

1. Close the project and run `scripts/setup_project.tcl` once. It adds the two new files to `simplePG.xpr`.
2. Open `simplePG.xpr`. In **Simulation Sources**, right-click `tb_simple_pg_load_ctrl` → **Set as Top**. Set the simulation run time to 30 µs, or use **Run All**.
3. **Run Behavioral Simulation**. Add `pulse`, `dut/state`, `dut/window_cnt`, `dut/target`, `cntvaluein`, `load`, `delayed_cntvalueout`, `ref_out` and `delayed_out` to the waveform. Zoom in around 7.4 µs to see the 31 → 0 update in four loads.

The Tcl console should print `PASS: all Stage 6A checks`. The testbench uses the real PWM, the two real channels and the Vivado ODELAYE3 model. It checks:

- After configuration, `applied_taps` = 20 (`DELAY_VALUE`).
- Requests 23, 31, 0 and 17 give exactly 1, 1, 4 and 3 loads. `applied_taps` reaches each value.
- For every `LOAD`: one cycle long, `CNTVALUEIN` stable one cycle before, step of at most 8 taps, at least 4 cycles after the previous `LOAD`, while the pulse is low, and at least 20 ns away from any pulse edge on the delayed path.
- Holding `load_request` high for 3 PWM periods (while changing `requested_taps`) gives no further load. A request equal to the current value gives no load.
- Reset during a multi-step update stops it (17 → 9, the rest not done). A `load_request` held high through reset does not restart it.
- Every delayed pulse (23 in total) is 50 ns wide, and its rising edge follows `ref_out` by exactly the model delay of the tap value at that time.

## Stage 5: reproduce

Design: `rtl/simple_pg_output.v`: one PWM → two `simple_pg_channel` instances (`rtl/simple_pg_channel.v`), 0 and 20 taps → `ref_out` (N5) and `delayed_out` (M2).

### Update the block design

The ports of `simple_pg_output` changed from `pulse_out` to `ref_out` and `delayed_out`. Close the project in the GUI and run `scripts/setup_project.tcl` once (see "Vivado project" above). It adds `simple_pg_channel.v`, refreshes the `output_path` block, replaces the `pulse_out` port with the two new ports, and regenerates `system_wrapper.v`. The two critical warnings about `pulse_out` not being found on the upgraded cell are expected.

### Simulation

1. Open `simplePG.xpr`. The simulation top is `tb_simple_pg_output`. The run time is set to 20 µs.
2. **Run Simulation → Run Behavioral Simulation.**
3. Add `dut/pulse`, `dut/ref_channel/pulse_ddr`, `ref_out`, `dut/delayed_channel/pulse_ddr`, `delayed_out`, `dut/ref_applied_taps`, `dut/delayed_applied_taps`, `clk` and `pl_resetn` to the waveform. Click **Restart**, then **Run All**, then **Zoom Fit**. Zoom in on a rising edge to see the 80 ps difference between `ref_out` and `delayed_out`.

The Tcl console should print `PASS: all Stage 5 checks`. The testbench checks:

- Both outputs are low after power-up.
- PWM register → `ref_out` latency is one clock cycle plus model delays (10.244 ns).
- `CNTVALUEOUT` reads 0 (ref) and 20 (delayed). ODDRE1 → pin delay is 0.144 ns and 0.224 ns, matching the model.
- Over several pulses, the relative rising-edge and falling-edge delays are both 0.080 ns. Both outputs have 50 ns high time and a 1,000 ns period.
- Reset in the middle of a pulse forces both pins low immediately. Pulses are correct again after reset is released.

To run the Stage 1 testbench instead, right-click `tb_simple_pg_pwm` in **Simulation Sources** and choose **Set as Top**.

### Bitstream

Click **Generate Bitstream**. The results are:

- Bitstream: `simplePG.runs/impl_1/system_wrapper.bit`.
- PS initialization script for JTAG programming: `simplePG.gen/sources_1/bd/system/ip/system_ps_0/psu_init.tcl`.

To check placement, use **Open Implemented Design** and search for `output_register`, `output_delay` and `output_buffer`. You should find:

| Channel | OSERDESE3 / ODELAYE3 | OBUF | Pin |
|---|---|---|---|
| `ref_channel` | `BITSLICE_RX_TX_X0Y67` | `IOB_X2Y67` | N5 |
| `delayed_channel` | `BITSLICE_RX_TX_X0Y69` | `IOB_X2Y69` | M2 |

`DELAY_VALUE` should be 0 and 20. `report_methodology` gives TIMING-18 (no output delay) for the two outputs. This is expected, as in Stage 4. To get the clock-to-pad table above, run `report_datasheet` on the implemented design.

### Hardware check (when the board is available)

See "How to measure" above. Expected: two 1 MHz, 50 ns pulse trains. The delayed channel is later by the 20-tap delay plus the fixed skew. Neither value is known yet.
