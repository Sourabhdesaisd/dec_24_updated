//==============================================================================
// usb2_cdr_hs_error_detection : parallel edge detect + timing error
//   The window is 8 samples (2 UI).  The first (oldest) edge is used.
//   edge_pos = edge position inside its UI, in 1/4 UI (0..3).
//   ted = edge position - (bit centre + 0.5 UI), wrapped, 1 LSB = 1/64 UI.
//   ted > 0 : edge late, move the sampling point later.
//==============================================================================
module usb2_cdr_hs_error_detection (
    input  wire              clk_hs,
    input  wire              rstn,
    input  wire        [7:0] smp,
    output reg         [7:0] win,          // samples that belong to edge_*
    output reg               prev_bit,     // sample just before win[0]
    output reg               edge_found,
    output reg         [1:0] edge_pos,
    input  wire        [5:0] phase_top,    // bit-centre position in the UI, 1/64 UI
    output wire signed [5:0] ted
);
    wire [7:0] e = smp ^ {smp[6:0], win[7]};

    // first edge, position modulo one UI
    wire [1:0] first_pos = e[0] ? 2'd0 : e[1] ? 2'd1 : e[2] ? 2'd2 : e[3] ? 2'd3 :
                           e[4] ? 2'd0 : e[5] ? 2'd1 : e[6] ? 2'd2 : 2'd3;

    always @(posedge clk_hs or negedge rstn) begin
        if (!rstn) begin
            win <= 8'hFF; prev_bit <= 1'b1; edge_found <= 1'b0; edge_pos <= 2'd0;
        end else begin
            win        <= smp;
            prev_bit   <= win[7];
            edge_found <= |e;
            edge_pos   <= first_pos;
        end
    end

    assign ted = $signed({edge_pos, 4'b0000} - phase_top - 6'd32);
endmodule

