`timescale 1ns/1ps

module fifo_tb;

    localparam DATA_WIDTH = 8;
    localparam DEPTH      = 16;
    localparam PTR_WIDTH  = $clog2(DEPTH);

    reg                     clk = 0;
    reg                     rst = 1;
    reg                     wr_en = 0;
    reg  [DATA_WIDTH-1:0]   wr_data = 0;
    reg                     rd_en = 0;
    wire [DATA_WIDTH-1:0]   rd_data;
    wire                    full;
    wire                    empty;
    wire [PTR_WIDTH:0]      count;

    integer pass_count = 0;
    integer fail_count = 0;
    integer i;

    // reference model: a simple queue mirrored in the testbench
    // to know what value we *expect* to read back
    reg [DATA_WIDTH-1:0] ref_queue [0:255];
    integer ref_head, ref_tail, ref_size;

    always #5 clk = ~clk;

    sync_fifo #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(DEPTH)) DUT (
        .clk(clk), .rst(rst),
        .wr_en(wr_en), .wr_data(wr_data),
        .rd_en(rd_en), .rd_data(rd_data),
        .full(full), .empty(empty), .count(count)
    );

    task reset_ref;
        begin
            ref_head = 0;
            ref_tail = 0;
            ref_size = 0;
        end
    endtask

    task ref_push(input [DATA_WIDTH-1:0] d);
        begin
            ref_queue[ref_tail] = d;
            ref_tail = (ref_tail + 1) % 256;
            ref_size = ref_size + 1;
        end
    endtask

    task ref_pop(output [DATA_WIDTH-1:0] d);
        begin
            d = ref_queue[ref_head];
            ref_head = (ref_head + 1) % 256;
            ref_size = ref_size - 1;
        end
    endtask

    task check(input [255:0] label, input condition);
        begin
            if (condition) begin
                $display("PASS [%0s]", label);
                pass_count = pass_count + 1;
            end else begin
                $display("FAIL [%0s]", label);
                fail_count = fail_count + 1;
            end
        end
    endtask

    task do_write(input [DATA_WIDTH-1:0] d);
        reg was_full;
        begin
            was_full = full;   // capture BEFORE the write happens
            @(negedge clk);
            wr_en   = 1;
            wr_data = d;
            @(negedge clk);
            wr_en   = 0;
            if (!was_full) ref_push(d);   // mirror only if it actually went in
        end
    endtask

    reg empty_was_asserted;


    initial begin
        $dumpfile("fifo_tb.vcd");
        $dumpvars(0, fifo_tb);

        reset_ref;

        rst = 1;
        repeat (3) @(posedge clk);
        rst = 0;
        repeat (3) @(posedge clk);

        // 1) Basic write then read, verify data + empty/full flags
        $display("\n--- Basic Write/Read ---");
        check("empty_flag_after_reset", empty == 1'b1);
        check("full_flag_after_reset",  full  == 1'b0);

        do_write(8'hA1);
        @(posedge clk);
        check("not_empty_after_one_write", empty == 1'b0);

        @(negedge clk);
        rd_en = 1;
        @(negedge clk);
        rd_en = 0;
        @(posedge clk);
        check("basic_read_data_correct", rd_data == 8'hA1);
        check("empty_after_reading_only_item", empty == 1'b1);

        // 2) Fill FIFO completely, verify full flag asserts
        //    exactly at DEPTH writes, and overflow protection:
        //    an extra write while full must NOT corrupt data.
        $display("\n--- Fill to Full + Overflow Protection ---");
        reset_ref;
        rst = 1; @(posedge clk); rst = 0; @(posedge clk);

        for (i = 0; i < DEPTH; i = i + 1) begin
            do_write(8'h10 + i);
        end
        @(posedge clk);
        check("full_flag_after_depth_writes", full == 1'b1);
        check("count_equals_depth", count == DEPTH);

        // attempt to overflow: one extra write while full
        @(negedge clk);
        wr_en   = 1;
        wr_data = 8'hFF;   // should be dropped, not stored
        @(negedge clk);
        wr_en   = 0;
        @(posedge clk);
        check("count_unchanged_after_overflow_attempt", count == DEPTH);

        // now drain everything and confirm the overflow byte (0xFF)
        // never appears in the data stream, in the correct order
        for (i = 0; i < DEPTH; i = i + 1) begin
            @(negedge clk);
            rd_en = 1;
            @(negedge clk);
            rd_en = 0;
            @(posedge clk);
            check("data_matches_after_full_drain", rd_data == (8'h10 + i));
        end
        check("empty_after_full_drain", empty == 1'b1);

        // 3) Underflow protection: attempt to read while empty
        //    must not corrupt state or produce garbage that
        //    looks like real data on a subsequent write/read.
        $display("\n--- Underflow Protection ---");
        @(negedge clk);
        rd_en = 1;                 // FIFO is already empty here
        @(negedge clk);
        rd_en = 0;
        @(posedge clk);
        check("count_stays_zero_after_underflow_attempt", count == 0);
        check("still_empty_after_underflow_attempt", empty == 1'b1);

        // confirm FIFO still works normally after the underflow attempt
        do_write(8'h77);
        @(negedge clk);
        rd_en = 1;
        @(negedge clk);
        rd_en = 0;
        @(posedge clk);
        check("normal_operation_after_underflow_attempt", rd_data == 8'h77);

        // 4) Simultaneous read+write while FIFO holds data:
        //    count must stay the same, order must stay correct.
        $display("\n--- Simultaneous Read + Write ---");
        reset_ref;
        rst = 1; @(posedge clk); rst = 0; @(posedge clk);

        do_write(8'h01);
        do_write(8'h02);
        @(posedge clk);
        check("count_is_2_before_simultaneous_op", count == 2);

        @(negedge clk);
        wr_en   = 1; wr_data = 8'h03;
        rd_en   = 1;
        @(negedge clk);
        wr_en   = 0; rd_en = 0;
        @(posedge clk);
        check("count_unchanged_after_simultaneous_rw", count == 2);
        check("simultaneous_rw_read_correct_value", rd_data == 8'h01);

        // drain remaining two, expect 0x02 then 0x03
        @(negedge clk); rd_en = 1; @(negedge clk); rd_en = 0; @(posedge clk);
        check("post_simultaneous_read_1", rd_data == 8'h02);
        @(negedge clk); rd_en = 1; @(negedge clk); rd_en = 0; @(posedge clk);
        check("post_simultaneous_read_2", rd_data == 8'h03);
        check("empty_after_final_drain", empty == 1'b1);

        // 5) Randomized stress test: interleaved random
        //    writes and reads, cross-checked against a
        //    reference queue model.
        $display("\n--- Randomized Stress Test ---");
        reset_ref;
        rst = 1; @(posedge clk); rst = 0; @(posedge clk);

        begin : random_test
            integer op, k;
            reg [DATA_WIDTH-1:0] rnd_data, expected_data;
            for (k = 0; k < 200; k = k + 1) begin
                op = $random % 3;   // 0,1 = write-biased, 2 = read
                if (op != 2 && ref_size < DEPTH) begin
                    rnd_data = $random;
                    do_write(rnd_data);
                end else if (ref_size > 0) begin
                    @(negedge clk);
                    rd_en = 1;
                    @(negedge clk);
                    rd_en = 0;
                    @(posedge clk);
                    ref_pop(expected_data);
                    check("random_stress_data_match", rd_data == expected_data);
                end
            end

            // drain whatever's left and verify order
            while (ref_size > 0) begin
                @(negedge clk);
                rd_en = 1;
                @(negedge clk);
                rd_en = 0;
                @(posedge clk);
                ref_pop(expected_data);
                check("random_stress_final_drain_match", rd_data == expected_data);
            end
        end

        // Summary
        $display("\n============================================");
        $display("TOTAL: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0)
            $display("ALL TESTS PASSED");
        else
            $display("SOME TESTS FAILED -- see log above");
        $display("============================================");

        $finish;
    end

endmodule
