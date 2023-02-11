//==============================================================================
// usb2_cdr_sampler
//   Tap_pick : at the data strobe the NCO shows the residual r (0 <= r < step) after the wrap.
//              tap = sample_window[ r >= step/2 ]   -> sample nearest to the bit centre
//              (works for any OS; the old phase_idx/phase_frac slice assumed OS = 2^n)
//   Out regs : recovered_data / rx_bit_valid / dp_out / dm_out load on the data strobe.
//   dp/dm    : captured on the early (centre-of-input) strobe, released with the data.
//   recovered_bit_clk = early strobe (EARLY_EN) or data strobe (HS / EARLY_EN = 0).
//==============================================================================
module usb2_cdr_sampler #(
    parameter OS  = 40,
    parameter W   = 24
)(
    input  wire                clk_sys,
    input  wire                rstn,
    input  wire                ce,
    input  wire                d_p_sync,
    input  wire                d_n_sync,
    input  wire [OS-1:0]       sample_window,
    input  wire [W-1:0]        phase,
    input  wire [W-1:0]        step_eff,
    input  wire                bit_strobe,
    input  wire                early_strobe,
    input  wire                early_en,
    output wire                sample_tap,
    output wire                sel_o,
    output reg                 recovered_bit_clk,
    output reg                 dp_out,
    output reg                 dm_out,
    output reg                 recovered_data,
    output wire                rx_bit_valid
);
    wire sel = (phase >= (step_eff >> 1));
    assign sel_o = sel;
    assign sample_tap = sample_window[sel];

    // ctr = bit_strobe of the top level: 1 clk pulse at the bit centre (LS/FS: early strobe, HS: data strobe).
    // dp_out / dm_out / rx_bit_valid change in the SAME cycle as the strobe pulse starts: during the pulse
    // they pass the live d_p_sync / d_n_sync, and the value is registered at the end of the pulse and held
    // until the next strobe.
    wire ctr = early_en ? early_strobe : bit_strobe;

    // dp_out / dm_out take the live synchronised line levels (micro-architecture section 3.7), LS / FS / HS.
    wire dp_new = d_p_sync;
    wire dm_new = d_n_sync;

    // strobe and line values registered together: outputs come 1 clk later, glitch free
    assign rx_bit_valid = recovered_bit_clk;

    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            recovered_bit_clk <= 1'b0;
            dp_out            <= 1'b1;
            dm_out            <= 1'b0;
        end else begin
            recovered_bit_clk <= ctr;
            if (ctr) begin
                dp_out <= dp_new;
                dm_out <= dm_new;
            end
        end
    end

    // internal recovered bit: still taken at the data strobe (needs the sample window), not a top-level output
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn)          recovered_data <= 1'b1;
        else if (bit_strobe) recovered_data <= sample_tap;
    end

endmodule
