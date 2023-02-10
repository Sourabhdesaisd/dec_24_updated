//==============================================================================
// usb2_cdr_hs_sampler : small FIFO, 240 MHz write side, 480 MHz read side
//   write : 0..3 bits per clk_hs (2 nominal)
//   read  : at most 1 bit per clk_sys, so the output port is unchanged
//   line quiet and FIFO empty : SE0 (HS idle) is reported every clk_sys, so the
//           receive logic can re-arm its SYNC search for the next packet
//   clk_hs is clk_sys divided by 2 (synchronous clocks), so the pointer and data
//   are read directly; constrain clk_hs as a generated clock.
//   A fast transmitter gives slightly more than 2 bits per write clock; the
//   excess is buffered during the packet and drained after it.
//==============================================================================
module usb2_cdr_hs_sampler (
    input  wire       clk_sys,      // 480 MHz
    input  wire       clk_hs,       // 240 MHz
    input  wire       rstn,
    input  wire       en,
    input  wire [1:0] n_bits,
    input  wire [2:0] bits,
    input  wire       idle,
    output reg        dp_out,
    output reg        dm_out,
    output reg        bit_valid
);
    reg [31:0] mem;
    reg [5:0]  wr, rd;
    wire [4:0] wr0 = wr[4:0];
    wire [4:0] wr1 = wr[4:0] + 5'd1;
    wire [4:0] wr2 = wr[4:0] + 5'd2;
    wire       have = (wr != rd);

    always @(posedge clk_hs or negedge rstn) begin
        if (!rstn) begin
            mem <= 32'hFFFF_FFFF; wr <= 6'd0;
        end else if (!en) begin
            wr <= 6'd0;
        end else begin
            if (n_bits != 2'd0) mem[wr0] <= bits[0];
            if (n_bits >= 2'd2) mem[wr1] <= bits[1];
            if (n_bits == 2'd3) mem[wr2] <= bits[2];
            wr <= wr + {4'd0, n_bits};
        end
    end

    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            rd <= 6'd0; dp_out <= 1'b1; dm_out <= 1'b0; bit_valid <= 1'b0;
        end else if (!en) begin
            rd <= 6'd0; dp_out <= 1'b1; dm_out <= 1'b0; bit_valid <= 1'b0;
        end else begin
            bit_valid <= have | idle;
            if (have) begin
                dp_out <=  mem[rd[4:0]];
                dm_out <= ~mem[rd[4:0]];
                rd     <= rd + 6'd1;
            end else if (idle) begin
                dp_out <= 1'b0;
                dm_out <= 1'b0;
            end
        end
    end
endmodule

