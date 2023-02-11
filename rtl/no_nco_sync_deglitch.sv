module usb_fs_ls_sync_deglitch #(
       parameter int unsigned DEGLITCH_CNT = 1
) (
    input  logic clk,
    input  logic rst_n,
    input  logic en,

    // Idle line state (runtime, set by the core from speed)
    input  logic idle_dp,
    input  logic idle_dm,

    input  logic dp,
    input  logic dm,

    output logic dp_sync,
    output logic dm_sync
);
    // Synchronizer registers
    logic dp_meta, dp_ff;
    logic dm_meta, dm_ff;

    // Two-flop synchronizer
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // constant reset value = FS J idle (D+ = 1, D- = 0); the speed-dependent
            // idle level is loaded synchronously below while the core is disabled
            dp_meta <= 1'b1;
            dp_ff   <= 1'b1;

            dm_meta <= 1'b0;
            dm_ff   <= 1'b0;
        end
        else if (!en) begin
            dp_meta <= idle_dp;
            dp_ff   <= idle_dp;

            dm_meta <= idle_dm;
            dm_ff   <= idle_dm;
        end
        else begin
            dp_meta <= dp;
            dp_ff   <= dp_meta;

            dm_meta <= dm;
            dm_ff   <= dm_meta;
        end
    end

    // 2-FF synchronizer output only (no deglitch filter)
    // DEGLITCH_CNT is unused; kept so the existing instantiation still compiles
    assign dp_sync = dp_ff;
    assign dm_sync = dm_ff;

endmodule
