`timescale 1ns/1ps

// Stage 6B testbench: the complete block design (system_wrapper).
// The Zynq UltraScale+ PS is replaced by its Vivado simulation model (the
// Zynq UltraScale+ VIP), which generates pl_clk0 / pl_resetn0 and issues real
// AXI transactions on M_AXI_HPM0_FPD through the AXI Interconnect to AXI GPIO.
//
// This is the register-level sequence that software will use in Stage 6C:
//   GPIO_DATA  (0xA000_0000) write: [4:0] requested_taps, [5] load_request, [6] reset
//   GPIO2_DATA (0xA000_0008) read : [4:0] applied_taps
module tb_system_axi;
    wire ref_out, delayed_out;

    system_wrapper dut (.ref_out(ref_out), .delayed_out(delayed_out));

    localparam [31:0] GPIO_BASE  = 32'hA000_0000;
    localparam [31:0] GPIO_DATA  = GPIO_BASE + 32'h00;
    localparam [31:0] GPIO2_DATA = GPIO_BASE + 32'h08;
    localparam int    LOAD_BIT = 5, RESET_BIT = 6;

    // Path to the internal output_path instance (for checks only).
    `define OUT dut.system_i.output_path.inst

    function automatic bit near(realtime a, realtime b);
        return (a - b < 0.001) && (b - a < 0.001);
    endfunction

    // Vivado 2020.2 ULTRASCALE_PLUS ODELAYE3 model delay in ns (not hardware).
    function automatic real model_delay_ns(input [8:0] taps);
        return (taps[2:0]*4 + taps[8:3]*32 + 60 + 32 + 32 + 20) / 1000.0;
    endfunction

    // ---------------------------------------------------------------- AXI
    task automatic axi_write(input [31:0] addr, input [31:0] value);
        reg [1023:0] data;
        reg [1:0]    resp;
        data = '0;
        data[31:0] = value;
        dut.system_i.ps.inst.write_data(addr, 4, data, resp);
        if (resp !== 2'b00) $fatal(1, "AXI write 0x%08h: response %b", addr, resp);
    endtask

    task automatic axi_read(input [31:0] addr, output [31:0] value);
        reg [1023:0] data;
        reg [1:0]    resp;
        dut.system_i.ps.inst.read_data(addr, 4, data, resp);
        if (resp !== 2'b00) $fatal(1, "AXI read 0x%08h: response %b", addr, resp);
        value = data[31:0];
    endtask

    // The Stage 6C software sequence.
    task automatic set_taps(input [4:0] taps);
        reg [31:0] rd;
        int polls = 0;
        axi_write(GPIO_DATA, {27'd0, taps});                      // 1. value, load_request = 0
        axi_write(GPIO_DATA, {27'd0, 1'b0, 1'b1, taps} );         // 2. load_request 0 -> 1
        do begin                                                  // 3. poll GPIO2_DATA
            axi_read(GPIO2_DATA, rd);
            polls++;
            if (polls > 1000) $fatal(1, "applied_taps did not reach %0d", taps);
        end while (rd[4:0] !== taps);
        axi_write(GPIO_DATA, {27'd0, taps});                      // 4. load_request back to 0
        $display("INFO: %t set_taps(%0d): GPIO2_DATA = 0x%08h after %0d reads", $realtime, taps, rd, polls);
    endtask

    // ---------------------------------------------------------------- monitors
    // Every LOAD seen by the delayed ODELAYE3 must happen while the pulse is
    // low and at most 8 taps from the current value (same rules as Stage 6A).
    int load_count = 0;
    always @(posedge `OUT.clk100)
        if (`OUT.delayed_load) begin
            int diff;
            diff = int'(`OUT.delayed_cntvaluein) - int'(`OUT.delayed_applied_taps);
            if (diff < 0) diff = -diff;
            if (diff > 8) $fatal(1, "LOAD step of %0d taps", diff);
            if (`OUT.pulse || ref_out || delayed_out) $fatal(1, "LOAD while a pulse is high");
            load_count++;
        end

    task automatic check_relative(input [8:0] taps);
        realtime r_ref, r_del, f_ref, f_del;
        wait (ref_out === 1'b0 && delayed_out === 1'b0);
        fork
            begin @(posedge ref_out);     r_ref = $realtime; end
            begin @(posedge delayed_out); r_del = $realtime; end
        join
        fork
            begin @(negedge ref_out);     f_ref = $realtime; end
            begin @(negedge delayed_out); f_del = $realtime; end
        join
        $display("INFO: %0d taps: rising delay %0.3f ns, falling delay %0.3f ns, widths %0.3f / %0.3f ns",
                 taps, r_del - r_ref, f_del - f_ref, f_ref - r_ref, f_del - r_del);
        if (!near(r_del - r_ref, model_delay_ns(taps) - model_delay_ns(0)) ||
            !near(f_del - f_ref, model_delay_ns(taps) - model_delay_ns(0)))
            $fatal(1, "Relative delay does not match %0d taps", taps);
        if (!near(f_ref - r_ref, 50.0) || !near(f_del - r_del, 50.0)) $fatal(1, "Unexpected width");
    endtask

    // ---------------------------------------------------------------- stimulus
    initial begin
        reg [31:0] rd;
        // Power-on reset of the PS model, then release the PL reset.
        dut.system_i.ps.inst.por_srstb_reset(1'b0);
        dut.system_i.ps.inst.fpga_soft_reset(32'h1);
        #200;
        dut.system_i.ps.inst.por_srstb_reset(1'b1);
        dut.system_i.ps.inst.fpga_soft_reset(32'h0);
        #2000;

        axi_read(GPIO2_DATA, rd);
        if (rd !== 32'd20) $fatal(1, "GPIO2_DATA = 0x%08h after reset, expected 20", rd);
        axi_read(GPIO_DATA, rd);
        $display("INFO: after reset GPIO_DATA = 0x%08h, GPIO2_DATA = 20", rd);
        check_relative(20);
        $display("PASS: AXI read of applied_taps = 20 after configuration");

        set_taps(5'd31);  check_relative(31);
        set_taps(5'd0);   check_relative(0);
        set_taps(5'd17);  check_relative(17);
        $display("PASS: AXI set_taps 31, 0, 17 with %0d LOADs, relative delay follows", load_count);

        // Holding load_request high and writing another value must not reload.
        begin
            int loads_before = load_count;
            axi_write(GPIO_DATA, {27'd0, 1'b0, 1'b1, 5'd17});
            axi_write(GPIO_DATA, {27'd0, 1'b0, 1'b1, 5'd3});     // still high: ignored
            #3000;
            axi_read(GPIO2_DATA, rd);
            if (load_count != loads_before || rd[4:0] !== 5'd17) $fatal(1, "Update without a 0 -> 1 load_request");
            axi_write(GPIO_DATA, {27'd0, 5'd17});
            $display("PASS: no update while load_request stays high");
        end

        // GPIO reset bit: load controller reset, delay keeps its value, pulses keep running.
        axi_write(GPIO_DATA, 32'd1 << RESET_BIT);
        #2000;
        axi_read(GPIO2_DATA, rd);
        if (rd[4:0] !== 5'd17) $fatal(1, "applied_taps changed during GPIO reset");
        check_relative(17);
        axi_write(GPIO_DATA, 32'd0);
        $display("PASS: GPIO reset bit keeps applied_taps and pulses");

        $display("PASS: all Stage 6B AXI checks");
        done = 1;
        $finish;
    end

    // XSim in Vivado can continue past $finish (e.g. a second "run all"),
    // so only report a timeout if the checks never completed.
    bit done = 0;
    initial begin
        #40000;
        if (!done) $fatal(1, "Timeout");
        else       $finish;
    end
endmodule
