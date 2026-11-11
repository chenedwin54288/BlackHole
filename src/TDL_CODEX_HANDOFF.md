# TDL FPGA project — ChatGPT-to-Codex handoff

**Purpose:** Context for continuing implementation, simulation, and hardware validation of a tapped-delay-line time-to-digital converter (TDC) in an AMD/Xilinx Zynq UltraScale+ FPGA. This is a technical summary of an extended design/debugging conversation, **not** a verbatim export of the chat. Treat measured/reported Vivado output as facts, distinguish estimates from measurements, and inspect current project sources before editing them.

## Immediate objective

Help debug **post-implementation timing simulation** of the physical CARRY8-based TDL and develop a clean, minimal Verilog testbench that shows an asynchronous event propagating into the TDL and getting captured at a **125 MHz** sampling clock. The user also experimented with a **500 MHz** testbench and may switch between the two. Final calibrated resolution requires real hardware characterization; simulated timing is not a measurement of real ~ps bin widths.

The last code the user shared included **two different `module tb_tdl_four_bank` declarations**. If both are present in the same compilation, remove/rename one. The first clocks at 125 MHz and triggers both events before 100 ns; the second clocks at 500 MHz and triggers after 120.5 ns but uses `$urandom_range(0.1, 1.5)`, which is inappropriate for real-valued picosecond offsets: `$urandom_range` uses integral arguments, not real-number ranges. Use deterministic real-valued `#` delays such as `#0.75` with `timescale 1ns/1ps`, or generate integer picoseconds and divide carefully.

## Background and paper

The implementation follows *Optimal Implementation of Tapped Delay Line Time-to-Digital Converters in 20 nm Xilinx UltraScale FPGAs*, Morabito et al., *Electronics* 2024, 13, 4888 (doi/article: https://www.mdpi.com/2079-9292/13/24/4888). The relevant architecture uses **four physical TDLs per measurement channel**, 60 CARRY8s per TDL, 8 CO taps per CARRY8 = 480 taps/TDL. One user project tests a single channel with four parallel TDLs. The paper's sample clock is **500 MHz** (2 ns period), with approximate ~5 ps/tap propagation on its studied hardware and average effective ~1.218 ps virtual bins; these are **not measured XCZU3EG performance**.

The user separately investigates White Rabbit (WR) FPGA time synchronization and timestamp integration. The immediate scope is the **independent physical TDL experiment**; do not invent a WR timing interface yet. White Rabbit switch/1PPS and synchronized frequency integration is a later stage.

## Tools, target part, board limitations

- Vivado synthesis/implementation target used so far: **`xczu3eg-sfvc784-2-e`**, selected to get a free-license development flow.
- Final planned physical board: **ZCU102 / XCZU9EG**, so this is *not* the same physical FPGA and bitstream. Any bitstream must target the exact fitted part/board. Location constraints and timing calibration need rework on the final device.
- No validated physical pulse input connector or I/O standards yet. For a hardware experiment, a pulse generator drives a **physical FPGA input edge** through voltage-appropriate GPIO or differential input conditioning, not UART/SPI/Ethernet/RS-232 message framing. UART/JTAG is only for control/readback.
- Simulation is not hardware characterization; ILA/JTAG and asynchronous event phase sweep with code-density histogram will be required on the board.

## Architecture

```
  event_in ------------------+-------------+-------------+
                             |             |             |
                  tdl_physical_0  tdl_physical_1 ... tdl_physical_3
                  60 CARRY8       60 CARRY8        60 CARRY8
                  480 DFFs        480 DFFs         480 DFFs
                      |               |                 |
                   sum1s_0         sum1s_1 ...         sum1s_3
                  9 pipelined 2:1 adder-tree stages (popcount)
                      |               |                 |
                      n0             n1          n2          n3
                       \            /              \        /
                        sum01 (11b)                   sum23 (11b)
                                  \                 /
                                virtual_code (12b)
                                        |
                                  cal_input[11:0]
```

`sum1s` pads each 480-bit capture vector to 512 bits, then runs a binary tree of additions with 9 register stages. Vivado optimizes constant-zero padding. `merge2` adds `n0+n1`, `n2+n3` in one registered stage, then their sum in another: **11 registered pipeline stages** from the taps capture to the merge result (plus the initial tap capture FF, depending on how latency origin is counted). Associate event/coarse time with its corresponding delayed decoded value; do not assume `cal_input` is valid in every cycle. Event held high causes later samples to saturate at 480 per TDL. For a future absolute timestamp with a following-edge sampled coarse counter, the fine propagation delay is typically subtracted from the sample-edge time; verify convention.

Physical TDL module structure (verify actual RTL):

```verilog
module tdl_physical #(parameter integer NUM_CARRY=60)(
    input wire event_in,
    input wire sample_clk,
    output wire [NUM_CARRY*8-1:0] taps_sampled
);
    localparam integer N_TAPS=NUM_CARRY*8;
    wire [NUM_CARRY:0] carry_link;
    (* KEEP="TRUE" *) wire [N_TAPS-1:0] taps_raw;
    assign carry_link[0]=event_in;
    genvar i;
    generate for (i=0;i<NUM_CARRY;i=i+1) begin: g_carry
        wire [7:0] co;
        (* DONT_TOUCH="TRUE" *)
        CARRY8 #(.CARRY_TYPE("SINGLE_CY8")) u_carry8 (
            .CI(carry_link[i]), .CI_TOP(1'b0),
            .DI(8'h00), .S(8'hFF), .CO(co), .O()
        );
        assign carry_link[i+1]=co[7];
        assign taps_raw[i*8 +: 8]=co;
    end endgenerate
    (* DONT_TOUCH="TRUE" *) reg [N_TAPS-1:0] tap_regs;
    always @(posedge sample_clk) tap_regs <= taps_raw;
    assign taps_sampled=tap_regs;
endmodule
```

`KEEP`/`DONT_TOUCH` do not fix physical placement or prevent all transformations; review routed design and actual connectivity.

## Real Vivado synthesis findings — confirmed

- FPGA has **6 clock regions**, in a 2 × 3 logical grid. Slice-site counts: X0Y0/X0Y1/X0Y2 each **1740**; X1Y0/X1Y1/X1Y2 each **1200**. Sum = **8820** CARRY8-capable slice sites.
- For clock region `X0Y0`, user queried `SLICE_X0` through `SLICE_X28`, each **60 sites Y0..Y59** (29 columns).
- Utilization report: **3831 LUTs**, **7694 FFs**, **254 CARRY8s** of **8820 available** (2.88%). Four physical TDLs contribute 240 CARRY8s, 1920 sampling FFs; **14 extra** CARRY8s implement arithmetic: two per each of four `sum1s` stage 9 = 8, two for each of `sum01`, `sum23`, `virtual_code` = 6. The numeric difference is fully explained by named instances in implemented-placement output.
- Hierarchical utilization:
  - Each `u_tdl0`..`u_tdl3`: **0 LUTs, 480 FFs** (CARRY8 resources are counted separately).
  - Each `sum0`..`sum3`: **950 LUTs, 1435 FFs**.
  - `mg2`: **31 LUTs, 34 FFs**.
- The user inspected one slice `SLICE_X26Y151`: `u_tdl0/g_carry[31].u_carry8` uses `SLICEL.CARRY8`, and the matching **eight** DFFs `u_tdl0/tap_regs_reg[248]`..`[255]` use `SLICEL.AFF`..`SLICEL.HFF` in the **same slice**. This **confirms local colocated capture for that slice**, but not all 240 slices automatically.

## Real Vivado physical placement — confirmed

All four physical TDL chains have 60 sequential, same-X, increasing-Y sites from Y120 to Y179:

| TDL instance | physical CARRY8 slice positions |
| --- | --- |
| `u_tdl0` | `SLICE_X26Y120` ... `SLICE_X26Y179` |
| `u_tdl1` | `SLICE_X33Y120` ... `SLICE_X33Y179` |
| `u_tdl2` | `SLICE_X47Y120` ... `SLICE_X47Y179` |
| `u_tdl3` | `SLICE_X38Y120` ... `SLICE_X38Y179` |

For example, `u_tdl0/g_carry[31].u_carry8 -> SLICE_X26Y151`; `g_carry[i]` maps to Y120+i for i=0..59. They fit in a 60-high clock-region row, but X26 vs X33/X38/X47 can straddle the horizontal clock-region columns. Check with `get_clock_regions -of_objects [get_sites SLICE_X26Y120]`, etc. Event distribution/skew across chains remains a calibration concern.

Arithmetic CARRY8 positions:

```
sum0/u_stage9/dout_reg[7]_i_1 -> SLICE_X30Y162
sum0/u_stage9/dout_reg[9]_i_1 -> SLICE_X30Y163
sum1/u_stage9/dout_reg[7]_i_1 -> SLICE_X36Y162
sum1/u_stage9/dout_reg[9]_i_1 -> SLICE_X36Y163
sum2/u_stage9/dout_reg[7]_i_1 -> SLICE_X44Y160
sum2/u_stage9/dout_reg[9]_i_1 -> SLICE_X44Y161
sum3/u_stage9/dout_reg[7]_i_1 -> SLICE_X42Y160
sum3/u_stage9/dout_reg[9]_i_1 -> SLICE_X42Y161
mg2/sum01_reg[10]_i_1 -> SLICE_X37Y163
mg2/sum01_reg[7]_i_1  -> SLICE_X37Y162
mg2/sum23_reg[10]_i_1 -> SLICE_X43Y161
mg2/sum23_reg[7]_i_1  -> SLICE_X43Y160
mg2/virtual_code_reg[11]_i_1 -> SLICE_X43Y163
mg2/virtual_code_reg[7]_i_1  -> SLICE_X43Y162
```

`dout_reg[7]_i_1` / `[9]_i_1` are **names of combinational carry logic** for different adder bit segments, not the only registered output bits. Data physically moves via routed LUT/interconnect/FF nets from Stage 9 output registers to `sum01`/`sum23` first-stage regs and finally `virtual_code` register. The uncolored scattered cells in Device view are mostly LUT arithmetic and FFs; highlighted arithmetic carry instances alone are not the entire decoder logic.

Useful Tcl:

```tcl
get_clock_regions
foreach cr [get_clock_regions] {
    set slices [get_sites -of_objects $cr -filter {SITE_TYPE =~ SLICE*}]
    puts "[get_property NAME $cr]: [llength $slices] slice sites"
}
set carries [get_cells -hier -filter {REF_NAME == CARRY8}]
puts "Total CARRY8s: [llength $carries]"
foreach cell $carries {puts "$cell -> [get_property LOC $cell]"}
set site [get_sites SLICE_X26Y151]
foreach cell [get_cells -of_objects $site] {
    puts "[get_property NAME $cell] | [get_property REF_NAME $cell] | [get_property BEL $cell]"
}
report_timing_summary -file timing_summary.rpt
```

## Timing simulation issue under investigation

Vivado **post-implementation timing simulation** uses an implemented netlist and **SDF**-annotated modeled cell/interconnect delays. It can show modeled CARRY8/tap propagation if relevant arcs are present and timing annotation succeeds; it is **not** a reliable experimental determination of 1–5 ps bins, actual DNL/INL, jitter, or metastability. Ensure testbench simulation precision and SDF annotation resolution are adequate. Inspect simulation warnings and individual CARRY8 `CO` taps, not just merged outputs.

The user displayed a waveform with `event_in` toggling twice but `tap_regs[479:0]`, `out[479:0]`, and `sum_bits` staying zero. The test pulses were **before 100 ns**. Suspected cause: Vivado post-synthesis/post-implementation netlist simulation has an initial **100 ns global set/reset (GSR)**, holding FFs reset during the pulses. This is a hypothesis to verify from the waveform and GSR signal, not proof of carry-chain malfunction. Repeat pulses **after 120 ns** and allow decoder/merger pipeline to flush. Verify `sample_clk` actually toggles at the DUT input, `event_in_IBUF`, early carry `CO`, `tap_regs`, `sum_bits`, `cal_input` in this order.

At **125 MHz**, clock period 8 ns, while the nominal paper TDL span is ~2.4 ns, so it **cannot cover all event phases of an 8 ns cycle**. But it can still demonstrate the chain if an event is deliberately injected ~1 ns before a capture edge. For proof of intermediate thermometer count, choose timing close to an edge, e.g. event ~170.75 ns, clock edge at 172 ns (if clk starts low and toggles every 4 ns). The TDL may see unexpected results if actual SDF timing differs or if the event path and clock have modeled external delays. At **500 MHz** (2 ns period), nominal full-cycle coverage is plausible but timing closure is harder. Do not assume simulated actual tap increment = 5ps.

## Testbench hygiene / current code issues

The user most recently posted two complete `tb_tdl_four_bank` modules in one message, both with the same module name:

- Version A: `always #4 sample_clk = ~sample_clk;`, 125 MHz; first pulse after `#20; #($urandom_range(1,7));` (inside initial 100 ns GSR), 12 ns pulse width; second after 30+random ns; `#150` finish.
- Version B: `always #1 sample_clk = ~sample_clk;`, 500 MHz; starts `#120.5;` (past GSR), `#($urandom_range(0.1,1.5));` (**invalid choice for fractional random range**), 0.4 ns pulse width, 30 ns spacing, finishes 150 ns later.

Use only one top-level `tb_tdl_four_bank` at a time. Choose clock explicitly. For now, prefer deterministic pulse timing after GSR. Avoid assuming a 400 ps pulse is captured at 125 MHz (it may fall between sample edges); at 500 MHz it also can miss a sample depending on phase. To exercise a captured partial thermometer code, set event near a sampling edge but keep it high across that edge, with enough idle time for a low reset before the next test pulse.

Minimal *illustrative* 125 MHz testbench stimulus (verify module ports/top are correct; long pulse can generate full/saturated captures on later edges):

```verilog
`timescale 1ns/1ps
module tb_tdl_four_bank;
    reg event_in = 1'b0;
    reg sample_clk = 1'b0;
    wire [11:0] cal_input;
    tdl_four_bank #(.NUM_CARRY(60)) dut (
        .event_in(event_in), .sample_clk(sample_clk), .cal_input(cal_input)
    );
    always #4 sample_clk = ~sample_clk; // posedges at 4,12,20,...,172ns
    initial begin
        #170.750;
        event_in = 1'b1;     // 1.25ns before 172ns sample
        #12.000;
        event_in = 1'b0;
        #40;
        $finish;
    end
endmodule
```

The `cal_input` value may reflect full/saturated subsequent samples after pipeline latency; probe raw 480-bit TDL output and decoder outputs to observe the first valid partial count. For a precise post-implementation simulation, inspect the SDF-annotated netlist port names and potential timing-check X propagation and consider a simple **single physical TDL** DUT first to isolate this path.

## Hardware calibration and test plan

1. Get physical event pulses from a suitable external pulse/function generator → matched/correct voltage input → FPGA IBUF or IBUFDS → four CARRY8 CI inputs. Do **not** transmit event as a UART/SPI/RS-232 frame; the event is a physical edge.
2. Generate a clean 500 MHz or otherwise appropriate sampling clock using available board source and MMCM/Clocking Wizard, verifying timing constraints and board resources. 125 MHz is fine for early targeted-phase demonstration but not complete 8ns cycle coverage with this 480-tap line.
3. Capture raw sampled thermometer pattern and decoded `sum1s` results via ILA/JTAG, avoiding a debug footprint that destroys the TDL placement. Use one valid capture per pulse; held-high pulses produce full-chain count at later sample edges.
4. Run a **Code Density Test (CDT)** with many event phases distributed approximately uniformly over one sample period. Histogram merged virtual code n=0..1920. Estimate timing bin width: `CT[k] = h[k]/N * Tclk`; cumulative curve `CC[n] = sum_{k=0}^n CT[k]` (sign/edge vs center conventions to be defined). Can compute offline in Python at first.
5. Validate calibrated precision with stable known timing offsets or a known two-pulse interval; report accuracy/repeatability and DNL/INL, not simply average bin width.

## Nearby project documentation

Notion reference page, authored during previous conversation: https://app.notion.com/p/TDL-implementation-4142a96c1df18021afe9f546caa4efda . This may be inaccessible from Codex without a Notion connection; use this local document as baseline. The page includes Section 5 documenting XCZU3EG clock-region and CARRY8 site counts with Vivado Tcl queries.

## Suggested first request to Codex

> Please read this handoff and inspect my actual RTL and simulation sources. I want to debug the physical four-bank CARRY8 TDL post-implementation timing simulation. First make sure there is exactly one testbench top, generate asynchronous events **after 100ns GSR**, use **125 MHz** clock unless I change it, and observe early carry taps, sampled 480-bit thermometer data, and final merged 12-bit output with pipeline latency. Check Vivado SDF annotation logs and explain which changes are supported by the project. Do not assume the FPGA can really measure 1ps bins without calibration; do not modify RTL or XDC placement constraints without explaining why.
