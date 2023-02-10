//==============================================================================
// usb2_cdr_hs_oversampler : 8 samples per 240 MHz clock (2 UI, 1 sample = 1/4 UI)
//   Taps: d0 = rx, d1/d2/d3 = rx delayed by 1/4, 2/4, 3/4 UI.
//   posedge captures smp[0..3], negedge (1 UI later) captures smp[4..7].
//   smp[0] is the oldest, smp[7] the newest.
//   2-FF synchroniser: pos_q / neg_q sample the line, smp is the second stage.
//   negedge flop -> posedge flop is a half-cycle path (2.08 ns).
//==============================================================================
module usb2_cdr_hs_oversampler (
    input  wire       clk_hs,       // 240 MHz
    input  wire       rstn,
    input  wire       rx_hs,        // HS differential receiver output (async)
    output reg  [7:0] smp
);
    wire d1, d2, d3;
    usb2_cdr_hs_delay u_dly1 (.d_in(rx_hs), .d_out(d1));
    usb2_cdr_hs_delay u_dly2 (.d_in(d1),    .d_out(d2));
    usb2_cdr_hs_delay u_dly3 (.d_in(d2),    .d_out(d3));

    wire [3:0] taps = {rx_hs, d1, d2, d3};     // [0] = most delayed = oldest

    reg [3:0] pos_q, neg_q;
    always @(posedge clk_hs or negedge rstn) begin
        if (!rstn) pos_q <= 4'hF;
        else       pos_q <= taps;
    end
    always @(negedge clk_hs or negedge rstn) begin
        if (!rstn) neg_q <= 4'hF;
        else       neg_q <= taps;
    end

    // second synchroniser stage (pos_q / neg_q are the first)
    always @(posedge clk_hs or negedge rstn) begin
        if (!rstn) smp <= 8'hFF;
        else       smp <= {neg_q, pos_q};
    end
endmodule

