// Synchronous FIFO
// Parameterizable data width and depth.
// Provides full/empty flags and protects against overflow/underflow.
module sync_fifo #(
    parameter DATA_WIDTH = 8,
    parameter DEPTH      = 16                 // must be a power of 2
)(
    input  wire                    clk,
    input  wire                    rst,        // active-high synchronous reset

    input  wire                    wr_en,      // write enable
    input  wire [DATA_WIDTH-1:0]   wr_data,    // data to write

    input  wire                    rd_en,      // read enable
    output reg  [DATA_WIDTH-1:0]   rd_data,    // data read out

    output wire                    full,
    output wire                    empty,
    output wire [$clog2(DEPTH):0]  count       // number of elements currently stored
);

    localparam PTR_WIDTH = $clog2(DEPTH);

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    reg [PTR_WIDTH-1:0] wr_ptr;
    reg [PTR_WIDTH-1:0] rd_ptr;

    // one extra bit tracks the count directly -- simplest way to
    // distinguish "full" from "empty" for a synchronous FIFO
    reg [PTR_WIDTH:0] fifo_count;

    assign full  = (fifo_count == DEPTH);
    assign empty = (fifo_count == 0);
    assign count = fifo_count;

    wire do_write = wr_en && !full;
    wire do_read  = rd_en && !empty;

    always @(posedge clk) begin
        if (rst) begin
            wr_ptr     <= 0;
            rd_ptr     <= 0;
            fifo_count <= 0;
            rd_data    <= 0;
        end else begin

            // Write
            if (do_write) begin
                mem[wr_ptr] <= wr_data;
                wr_ptr      <= wr_ptr + 1'b1;
            end

            // Read
            if (do_read) begin
                rd_data <= mem[rd_ptr];
                rd_ptr  <= rd_ptr + 1'b1;
            end

            // Count update -- handles simultaneous read+write correctly
            case ({do_write, do_read})
                2'b10: fifo_count <= fifo_count + 1'b1;  // write only
                2'b01: fifo_count <= fifo_count - 1'b1;  // read only
                default: fifo_count <= fifo_count;       // both or neither -> no net change
            endcase
        end
    end

endmodule
