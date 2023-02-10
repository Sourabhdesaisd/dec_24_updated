`timescale 1ps/1fs

module top_tb #(
  parameter int EB_DEPTH   = 16,
  parameter int EB_PREFILL = 2
);

  import uvm_pkg::*;
  import usb_phy_pkg::*;
  import usb_tb_pkg::*;


  // ----------------------------------------------------------
  // PHY clock: nominal 480 MHz
  // ----------------------------------------------------------

  bit clk = 0;

  always #1041.666667 clk = ~clk;


  // ----------------------------------------------------------
  // Testbench interface
  // ----------------------------------------------------------

  usb_if vif(clk);

`ifdef USB_LS_FS_ONLY
  // A scoped regression may not select HS or a reserved capability.
  always @(vif.speed or dut.speed) begin
    if ((vif.speed === 2'b10) || (vif.speed === 2'b11) ||
        (dut.speed === 2'b10) || (dut.speed === 2'b11))
      $fatal(1, "LS/FS regression encountered an HS or reserved speed");
  end
`elsif USE_NCO_CDR
  // Fail explicitly if a test switches to HS during an LS/FS-only NCO run.
  always @(negedge clk) begin
    if (vif.rst_n === 1'b1 &&
        ((vif.speed === 2'b10) || (dut.speed === 2'b10)))
      $fatal(1, "NCO regression supports LS and FS only; HS was requested or entered");
  end
`endif

  initial
    vif.cycle_count = 0;

  always @(posedge clk)
    vif.cycle_count <= vif.cycle_count + 1;


  // ----------------------------------------------------------
  // SIE clock enable
  // ----------------------------------------------------------

  logic unused_sie_clk;
  logic raw_sie_clk_en;

  usb_sie_clk_gen #(
    .DIV(8)
  ) sie_clock (
    .clk        (clk),
    .rst_n      (vif.rst_n),
    .sie_clk    (unused_sie_clk),
    .sie_clk_en (raw_sie_clk_en)
  );

  assign vif.sie_clk_en = raw_sie_clk_en & vif.sie_gate;


  // ----------------------------------------------------------
  // Assertions
  // ----------------------------------------------------------

  usb_assertions assertions(vif);


  // ----------------------------------------------------------
  // PHY DUT
  // ----------------------------------------------------------

  phy_top #(
    .EB_DEPTH   (EB_DEPTH),
    .EB_PREFILL (EB_PREFILL)
  ) dut (

    // Clock and reset

    .clk              (clk),
    .rst_n            (vif.rst_n),

    // Speed capability and SIE enable

    .usb_speed        (vif.speed),
    .sie_clk_en       (vif.sie_clk_en),

    // Device-control inputs

    .connect_en       (vif.connect_en),
    .hs_squelch       (vif.hs_squelch),
    .wakeup_req       (vif.wakeup_req),

    // Updated test-mode interface

    .test_sel         (vif.test_sel),
    .test_mode_active (vif.test_mode_active),

    // Device-control outputs

    .phy_speed        (vif.phy_speed),
    .pu_en            (vif.pu_en),
    .hs_term_en       (vif.hs_term_en),
    .chirp_k_en       (vif.chirp_k_en),
    .resume_k_en      (vif.resume_k_en),
    .suspended        (vif.suspended),
    .bus_idle         (vif.bus_idle),

    // PHY transmitter outputs

    .dp               (vif.dp),
    .dm               (vif.dm),

    // Digital receiver inputs from the peer

    .analog_d_plus    (vif.analog_dp),
    .analog_d_minus   (vif.analog_dm),

    // SIE-to-PHY transmit interface

    .sof_packet       (vif.sof),
    .sie_data         (vif.sie_data),
    .sie_valid        (vif.sie_valid),
    .sie_sop          (vif.sie_sop),
    .sie_eop          (vif.sie_eop),
    .sie_ready        (vif.sie_ready),

    // PHY-to-SIE receive interface

    .DataOut          (vif.data_out),
    .RxValid          (vif.rx_valid),
    .RxActive         (vif.rx_active),

    // Byte-qualified RX packet markers

    .rx_sop           (vif.rx_sop),
    .rx_eop           (vif.rx_eop),

    // Individual RX status outputs

    .rx_stuff_err     (vif.rx_stuff_err),
    .rx_align_err     (vif.rx_align_err),
    .rx_line_err      (vif.rx_line_err),
    .rx_sync_err      (vif.rx_sync_err),
    .rx_bus_reset     (vif.rx_bus_reset)

  );


  // ----------------------------------------------------------
  // Internal observations for removed phy_top ports
  // ----------------------------------------------------------

  assign vif.tx_valid   = dut.tx_valid;
  assign vif.rx_error   = dut.RxError;
  assign vif.line_state = dut.LineState;


  // ----------------------------------------------------------
  // Elastic-buffer reference checker
  // ----------------------------------------------------------

  eb_reference_checker #(
    .DEPTH   (EB_DEPTH),
    .PREFILL (EB_PREFILL)
  ) eb_checker (

    .clk             (clk),
    .rst_n           (vif.rst_n),
    .sie_clk_en      (vif.sie_clk_en),

    // Inputs from RX control toward the elastic buffer

    .in_active       (dut.dut_rx.ctl_active),
    .in_valid        (dut.dut_rx.ctl_valid),
    .in_data         (dut.dut_rx.ctl_data),
    .in_sop          (dut.dut_rx.ctl_sop),
    .in_eop          (dut.dut_rx.ctl_eop),
    .in_error        (dut.dut_rx.ctl_error),
    .in_stuff_err    (dut.dut_rx.ctl_stuff_err),
    .in_align_err    (dut.dut_rx.ctl_align_err),
    .in_line_err     (dut.dut_rx.ctl_line_err),

    // SIE-facing outputs

    .DataOut         (vif.data_out),
    .RxValid         (vif.rx_valid),
    .RxActive        (vif.rx_active),
    .RxError         (vif.rx_error),
    .rx_sop          (vif.rx_sop),
    .rx_eop          (vif.rx_eop),
    .rx_stuff_err    (vif.rx_stuff_err),
    .rx_align_err    (vif.rx_align_err),
    .rx_line_err     (vif.rx_line_err),
    .rx_eb_overflow  (dut.rx_eb_overflow)

  );


  // ----------------------------------------------------------
  // Existing internal verification taps
  // ----------------------------------------------------------

  assign vif.phy01_eb_level =
    dut.dut_rx.u_eb.level;

  assign vif.phy01_selected_speed =
    dut.speed;

  assign vif.rx_eb_overflow =
    dut.rx_eb_overflow;

  assign vif.cdr_strobe =
    dut.recovered_bit_clk;

  assign vif.tx_underrun =
    dut.dut_tx.tx_underrun;

  assign vif.ctrl_drain =
    dut.dut_rx.u_ctrl.drain;

  assign vif.ctrl_sync_search_en =
    dut.dut_rx.u_ctrl.sync_search_en;

  assign vif.ctrl_line_j =
    dut.dut_rx.line_j;


  // ----------------------------------------------------------
  // CDR observations
  //
  // The functional observations below use the stable phy_top-level
  // CDR outputs. Only the edge-detect tap is implementation-specific.
  // The compile-time branch follows usb_cdr_sel's USE_NCO_CDR choice.
  //
  // Current NCO verification scope: LS and FS. NCO HS retimer taps
  // are not applicable and are tied low; do not run NCO HS tests.
  // ----------------------------------------------------------

  assign vif.cdr_dp_out = dut.d_plus;
  assign vif.cdr_dm_out = dut.d_minus;

`ifdef USE_NCO_CDR

  // usb_cdr_sel instantiates usb2_cdr_top as u_cdr in NCO mode.
  // edge_w is the NCO implementation's registered-domain edge input
  // (rx_s XOR rx_s_d); do not reference the non-NCO u_cdr_fs_ls path.
  assign vif.cdr_edge_detect = dut.dut_cdr.u_cdr.edge_w;

  // NCO has one LS/FS datapath, not separate FS/LS and HS retimers.
  // Keep legacy retimer-only interface taps deterministic while HS
  // verification is excluded from this NCO configuration.
  assign vif.cdr_impl_nco       = 1'b1;
  assign vif.cdr_nco_taps_valid = 1'b1;
  assign vif.cdr_nco_ce         = dut.dut_cdr.u_cdr.ce;
  assign vif.cdr_nco_locked     = dut.dut_cdr.u_cdr.locked;
  assign vif.cdr_nco_lock_state = dut.dut_cdr.u_cdr.fsm_state;
  assign vif.cdr_nco_phase = dut.dut_cdr.u_cdr.phase;
  assign vif.cdr_nco_step = dut.dut_cdr.u_cdr.step_eff;
  assign vif.cdr_nco_step_nom = dut.dut_cdr.u_cdr.step_nom;
  assign vif.cdr_nco_phase_adj = dut.dut_cdr.u_cdr.p_adj_g;
  assign vif.cdr_nco_reset_phase = dut.dut_cdr.u_cdr.reset_phase;
  assign vif.cdr_nco_acc_reset = dut.dut_cdr.u_cdr.acc_reset | ~dut.dut_cdr.u_cdr.en_eff;
  assign vif.cdr_nco_data_strobe = dut.dut_cdr.u_cdr.data_strobe;
  assign vif.cdr_nco_early_strobe = dut.dut_cdr.u_cdr.early_strobe;
  assign vif.cdr_nco_ted_valid = dut.dut_cdr.u_cdr.ted_valid;
  assign vif.cdr_nco_edge = dut.dut_cdr.u_cdr.edge_w;
  assign vif.cdr_nco_dg_enabled = (dut.dut_cdr.u_cdr.dg_w > 1);
  assign vif.cdr_nco_sync_dp = dut.dut_cdr.u_cdr.d_p_sync;
  assign vif.cdr_nco_sync_dm = dut.dut_cdr.u_cdr.d_n_sync;

  assign vif.cdr_is_hs       = dut.dut_cdr.u_cdr.is_hs;
  assign vif.cdr_hs_en       = 1'b0;
  assign vif.cdr_fsls_en     = ~dut.dut_cdr.u_cdr.is_hs;
  assign vif.cdr_hs_meta     = 2'b00;
  assign vif.cdr_hs_ff       = 2'b00;
  assign vif.cdr_hs_out      = 2'b00;
  assign vif.cdr_fsls_out    = {dut.d_plus, dut.d_minus};
  assign vif.cdr_hs_strobe   = 1'b0;
  assign vif.cdr_fsls_strobe = dut.recovered_bit_clk;

`else

  // NCO-only diagnostics are not available in the counter-based CDR.
  // Mark them invalid rather than inventing lock/CE status from unrelated
  // non-NCO implementation signals.
  assign vif.cdr_impl_nco       = 1'b0;
  assign vif.cdr_nco_taps_valid = 1'b0;
  assign vif.cdr_nco_ce         = 1'b0;
  assign vif.cdr_nco_locked     = 1'b0;
  assign vif.cdr_nco_lock_state = 2'b00;
  assign vif.cdr_nco_phase = '0;
  assign vif.cdr_nco_step = '0;
  assign vif.cdr_nco_step_nom = '0;
  assign vif.cdr_nco_phase_adj = '0;
  assign vif.cdr_nco_reset_phase = '0;
  assign vif.cdr_nco_acc_reset = 1'b0;
  assign vif.cdr_nco_data_strobe = 1'b0;
  assign vif.cdr_nco_early_strobe = 1'b0;
  assign vif.cdr_nco_ted_valid = 1'b0;
  assign vif.cdr_nco_edge = 1'b0;
  assign vif.cdr_nco_dg_enabled = 1'b0;
  assign vif.cdr_nco_sync_dp = 1'b0;
  assign vif.cdr_nco_sync_dm = 1'b0;

  // Non-NCO hierarchy includes the usb_cdr_sel.u_cdr wrapper level.
  // The previous testbench omitted this level and therefore referenced
  // paths that do not exist in the current RTL hierarchy.
  assign vif.cdr_edge_detect =
    dut.dut_cdr.u_cdr.u_cdr_fs_ls.edge_detect;

  // Existing non-NCO HS retimer observations. These remain available
  // for the existing non-NCO regression; they are not used to verify
  // NCO HS behavior.
  assign vif.cdr_is_hs =
    dut.dut_cdr.u_cdr.is_hs;

  assign vif.cdr_hs_en =
    dut.dut_cdr.u_cdr.u_cdr_hs.en;

  assign vif.cdr_fsls_en =
    dut.dut_cdr.u_cdr.u_cdr_fs_ls.en;

  assign vif.cdr_hs_meta = {
    dut.dut_cdr.u_cdr.u_cdr_hs.dp_meta,
    dut.dut_cdr.u_cdr.u_cdr_hs.dm_meta
  };

  assign vif.cdr_hs_ff = {
    dut.dut_cdr.u_cdr.u_cdr_hs.dp_ff,
    dut.dut_cdr.u_cdr.u_cdr_hs.dm_ff
  };

  assign vif.cdr_hs_out = {
    dut.dut_cdr.u_cdr.hs_dp_out,
    dut.dut_cdr.u_cdr.hs_dm_out
  };

  assign vif.cdr_fsls_out = {
    dut.dut_cdr.u_cdr.fsls_dp_out,
    dut.dut_cdr.u_cdr.fsls_dm_out
  };

  assign vif.cdr_hs_strobe =
    dut.dut_cdr.u_cdr.hs_strobe;

  assign vif.cdr_fsls_strobe =
    dut.dut_cdr.u_cdr.fsls_strobe;

`endif


  // ----------------------------------------------------------
  // Initial interface values and UVM start
  // ----------------------------------------------------------

  initial begin

    vif.rst_n      = 0;
    vif.sie_gate   = 1;
    vif.diag_mode  = 0;

    vif.sie_valid  = 0;
    vif.sie_data   = 0;
    vif.sie_sop    = 0;
    vif.sie_eop    = 0;
    vif.sof        = 0;

    vif.speed      = FS;

    vif.analog_dp  = 1;
    vif.analog_dm  = 0;

    vif.connect_en = 0;
    vif.hs_squelch = 1;
    vif.wakeup_req = 0;

    // Normal operation: test mode is inactive.
    vif.test_mode_active = 0;
    vif.test_sel         = 8'h00;

    uvm_config_db#(virtual usb_if)::set(
      null,
      "*",
      "vif",
      vif
    );

    run_test();

  end


  // ----------------------------------------------------------
  // SimVision waveform dump
  // ----------------------------------------------------------

  initial begin : WAVEFORM_DUMP

    $shm_open("wave.shm");
    $shm_probe("ACTMF");

  end

endmodule


