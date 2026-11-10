`timescale 1ns / 1ps

module uart_tb;

    reg        clk_50m;
    reg        clear;
    reg [7:0]  data_in;
    reg        Tx_en;
    reg        Rx_en;
    reg        ready_clr;

    wire       ready;
    wire       Tx_busy;
    wire [7:0] data_out;
    wire [7:0] LEDR;
    wire       Tx2;
    wire       serial_loopback;

    integer errors;

    // The project's top-level module is named "uart". Connect Tx directly to
    // Rx so each transmitted byte is received by the same UART instance.
    uart dut (
        .data_in  (data_in),
        .Tx_en    (Tx_en),
        .clear    (clear),
        .clk_50m  (clk_50m),
        .Tx       (serial_loopback),
        .Tx_busy  (Tx_busy),
        .Rx       (serial_loopback),
        .Rx_en    (Rx_en),
        .ready    (ready),
        .ready_clr(ready_clr),
        .data_out (data_out),
        .LEDR     (LEDR),
        .Tx2      (Tx2)
    );

    initial begin
        clk_50m   = 1'b0;
        clear     = 1'b0;
        data_in   = 8'h00;
        Tx_en     = 1'b0;
        Rx_en     = 1'b1;
        ready_clr = 1'b0;
        errors    = 0;
    end

    // 50 MHz clock: 20 ns period.
    always #10 clk_50m = ~clk_50m;

    task send_byte;
        input [7:0] byte_to_send;
        begin
            @(negedge clk_50m);
            data_in = byte_to_send;
            Tx_en   = 1'b1;

            @(negedge clk_50m);
            Tx_en = 1'b0;
        end
    endtask

    task clear_ready;
        begin
            @(negedge clk_50m);
            ready_clr = 1'b1;

            @(negedge clk_50m);
            ready_clr = 1'b0;
        end
    endtask

    task check_received_byte;
        input [7:0] expected;
        begin
            wait (Tx_busy);
            wait (!Tx_busy);
            wait (ready);

            if (data_out !== expected) begin
                $display("ERROR: expected 0x%02h, received 0x%02h", expected, data_out);
                errors = errors + 1;
            end else begin
                $display("PASS: received byte 0x%02h", data_out);
            end

            clear_ready;
        end
    endtask









    initial begin
        // The current uart module exposes clear, although it is not used by
        // its internal transmitter or receiver.
        @(negedge clk_50m);
        clear = 1'b1;
        @(negedge clk_50m);
        clear = 1'b0;

        send_byte(8'h41);
        check_received_byte(8'h41);

        send_byte(8'h55);
        check_received_byte(8'h55);
        

        if (errors == 0)
            $display("SUCCESS: all UART bytes were received correctly");
        else
            $display("FAILURE: %0d UART error(s)", errors);

        #400;
        $finish;
    end

    // Prevent a broken handshake from running the simulation forever.
    initial begin
        #2000000;
        $display("FAILURE: UART testbench timeout");
        $finish;
    end

endmodule
