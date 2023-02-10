//==============================================================================
// usb2_cdr_hs_phase_acc : loop filter + NCO + bit pick, 8 samples (2 UI) per clock
//   ph = position of the next bit centre from the start of the current window,
//        signed, 2^W = 1 UI = half a window.
//     ph < 0      : 3 bits in this window (transmitter faster)
//     0 <= ph < 1 : 2 bits (nominal)
//     ph >= 1     : 1 bit  (transmitter slower)
//   In all three cases the next position is the low W bits of ph.
//   The first edge of a packet loads ph = edge + 0.5 UI (instant phase lock),
//   then a PI loop tracks.  Kp = 2^-KP_SH, Ki = 2^-KI_SH, one update per 2 UI.
//   idle = no packet on the line (no edge for IDLE_CYC clocks).
//==============================================================================
module usb2_cdr_hs_phase_acc #(
    parameter W        = 16,
    parameter KP_SH    = 3,
    parameter KI_SH    = 9,       // KI_SH <= W-6
    parameter LIM      = 328,     // frequency word limit per 2 UI, 0.25 %
    parameter IDLE_CYC = 5        // no edge for this many clocks = packet over
)(
    input  wire              clk_hs,
    input  wire              rstn,
    input  wire              en,
    input  wire        [7:0] win,
    input  wire              prev_bit,
    input  wire              edge_found,
    input  wire        [1:0] edge_pos,
    input  wire signed [5:0] ted,
    output wire        [5:0] phase_top,
    output reg         [1:0] n_bits,      // 0 (idle), 1, 2 or 3
    output reg         [2:0] bits,        // bits[0] is the oldest
    output reg               idle         // 1 = line quiet
);
    reg                active;
    reg         [7:0]  idle_cnt;
    reg  signed [W+1:0] ph;
    reg  signed [W-1:0] freq;
    reg  signed [5:0]  ted_r;
    reg                ted_vld;

    wire start = en & ~active & edge_found;
    wire run   = en & (active | start);

    wire [1:0]          start_pos = edge_pos + 2'd2;                 // edge + 0.5 UI
    wire signed [W+1:0] ph_now    = start ? $signed({2'b00, start_pos, {(W-2){1'b0}}}) : ph;
    assign phase_top = ph_now[W-1 -: 6];

    wire under = ph_now[W+1];
    wire over  = ~under & ph_now[W];

    wire [1:0] idx    = ph_now[W-1 -: 2];
    wire       pick_a = win[{1'b0, idx}];       // bit centre in the first UI of the window
    wire       pick_b = win[{1'b1, idx}];       // bit centre in the second UI

    wire signed [W+1:0] ted_x = ted_r;
    wire signed [W+1:0] prop  = ted_vld ? (ted_x <<< (W-6-KP_SH)) : {(W+2){1'b0}};
    wire signed [W+1:0] integ = ted_vld ? (ted_x <<< (W-6-KI_SH)) : {(W+2){1'b0}};
    wire signed [W+1:0] freq_x = freq;
    wire signed [W+1:0] f_sum = freq_x + integ;
    wire signed [W+1:0] f_sat = (f_sum > LIM) ? LIM : (f_sum < -LIM) ? -LIM : f_sum;

    always @(posedge clk_hs or negedge rstn) begin
        if (!rstn) begin
            active <= 1'b0; idle_cnt <= 8'd0; ph <= {(W+2){1'b0}}; freq <= {W{1'b0}};
            ted_r <= 6'sd0; ted_vld <= 1'b0; n_bits <= 2'd0; bits <= 3'b111; idle <= 1'b1;
        end else if (!run) begin
            active <= 1'b0; idle_cnt <= 8'd0; freq <= {W{1'b0}};
            ted_vld <= 1'b0; n_bits <= 2'd0; idle <= 1'b1;
        end else begin
            idle     <= 1'b0;
            active   <= edge_found | (idle_cnt < IDLE_CYC-1);
            idle_cnt <= edge_found ? 8'd0 : idle_cnt + 1'b1;
            ph       <= $signed({2'b00, ph_now[W-1:0]}) + freq_x + prop;
            freq     <= f_sat[W-1:0];
            ted_r    <= ted;
            ted_vld  <= edge_found;
            n_bits   <= under ? 2'd3 : over ? 2'd1 : 2'd2;
            bits     <= under ? {pick_b, pick_a, prev_bit} :
                        over  ? {2'b11, pick_b}            :
                                {1'b1, pick_b, pick_a};
        end
    end
endmodule

