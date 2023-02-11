module usb_fs_ls_edge_detect (
    input  logic clk,
    input  logic rst_n,
    input  logic en,

    input  logic idle_dp,     // runtime idle level of D+ (set by the core)
    input  logic dp_sync,

    output logic edge_detect
);

    logic dp_prev;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            dp_prev <= 1'b1;         // constant reset = FS J idle; idle_dp loaded in the !en branch
        else if (!en)
            dp_prev <= idle_dp;
        else
            dp_prev <= dp_sync;
    end

    // Detect both rising and falling transitions
    assign edge_detect = en && (dp_sync ^ dp_prev);

endmodule
