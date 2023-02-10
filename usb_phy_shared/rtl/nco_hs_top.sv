//==============================================================================
// usb2_cdr_hs_top : HS (480 Mbps) CDR running on 240 MHz (clk_sys / 2)
//   oversampler (8 samples / 2 UI) -> error detection -> NCO / loop
//   -> sampler (1-bit serial out on clk_sys)
//==============================================================================
module usb2_cdr_hs_top #(
    parameter IDLE_UI = 10
)(
    input  wire clk_sys,      // 480 MHz
    input  wire rstn,
    input  wire en,
    input  wire rx_hs,
    output wire dp_out,
    output wire dm_out,
    output wire bit_valid
);
    // divide-by-2 : 240 MHz clock for the HS path
    // (synthesis: create_generated_clock -divide_by 2 on this flop output)
    reg clk_hs;
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) clk_hs <= 1'b0;
        else       clk_hs <= ~clk_hs;
    end

    wire [7:0] smp, win;
    wire       prev_bit, edge_found;
    wire [1:0] edge_pos, n_bits;
    wire [2:0] bits;
    wire [5:0] phase_top;
    wire       idle;
    wire signed [5:0] ted;

    usb2_cdr_hs_oversampler u_os (.clk_hs(clk_hs), .rstn(rstn), .rx_hs(rx_hs), .smp(smp));

    usb2_cdr_hs_error_detection u_ted (
        .clk_hs(clk_hs), .rstn(rstn), .smp(smp), .win(win), .prev_bit(prev_bit),
        .edge_found(edge_found), .edge_pos(edge_pos), .phase_top(phase_top), .ted(ted));

    usb2_cdr_hs_phase_acc #(.IDLE_CYC((IDLE_UI+1)/2)) u_nco (
        .clk_hs(clk_hs), .rstn(rstn), .en(en), .win(win), .prev_bit(prev_bit),
        .edge_found(edge_found), .edge_pos(edge_pos), .ted(ted), .phase_top(phase_top),
        .n_bits(n_bits), .bits(bits), .idle(idle));

    usb2_cdr_hs_sampler u_smp (
        .clk_sys(clk_sys), .clk_hs(clk_hs), .rstn(rstn), .en(en), .n_bits(n_bits), .bits(bits), .idle(idle),
        .dp_out(dp_out), .dm_out(dm_out), .bit_valid(bit_valid));
endmodule

