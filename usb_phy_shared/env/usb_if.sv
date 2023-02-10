interface usb_if(input logic clk);

  import usb_phy_pkg::*;


  // ----------------------------------------------------------
  // Reset, clock enable and testbench controls
  // ----------------------------------------------------------

  logic rst_n;
  logic sie_clk_en;
  logic sie_gate;
  logic diag_mode;

  int unsigned     sie_violation_count;
  longint unsigned cycle_count;


  // ----------------------------------------------------------
  // Device speed capability and active PHY speed
  // ----------------------------------------------------------

  speed_t speed;
  speed_t phy_speed;


  // ----------------------------------------------------------
  // Device-control inputs
  // ----------------------------------------------------------

  logic connect_en;
  logic hs_squelch;
  logic wakeup_req;

  // test_sel is valid only while test_mode_active is asserted.
  logic       test_mode_active;
  logic [7:0] test_sel;


  // ----------------------------------------------------------
  // Device-control outputs
  // ----------------------------------------------------------

  logic pu_en;
  logic hs_term_en;
  logic chirp_k_en;
  logic resume_k_en;
  logic suspended;

  // Registered at the SIE clock-enable boundary.
  logic bus_idle;


  // ----------------------------------------------------------
  // SIE-to-PHY TX interface
  // ----------------------------------------------------------

  logic sof;

  logic sie_valid;
  logic sie_sop;
  logic sie_eop;
  logic sie_ready;

  logic [7:0] sie_data;


  // ----------------------------------------------------------
  // PHY-to-SIE RX interface
  // ----------------------------------------------------------

  logic [7:0] data_out;

  logic rx_valid;
  logic rx_active;
  logic rx_sop;
  logic rx_eop;

  logic rx_stuff_err;
  logic rx_align_err;
  logic rx_line_err;
  logic rx_sync_err;
  logic rx_bus_reset;


  // ----------------------------------------------------------
  // Digital PHY line signals
  // ----------------------------------------------------------

  logic dp;
  logic dm;

  logic analog_dp;
  logic analog_dm;


  // ----------------------------------------------------------
  // Internal observations for removed phy_top ports
  //
  // These are verification taps, not PHY ports.
  // ----------------------------------------------------------

  logic       tx_valid;
  logic       rx_error;
  logic [1:0] line_state;


  // ----------------------------------------------------------
  // Other internal verification taps
  // ----------------------------------------------------------

  logic rx_eb_overflow;
  logic cdr_strobe;
  logic tx_underrun;


  // ----------------------------------------------------------
  // CDR first-strobe alignment observations
  // ----------------------------------------------------------

  logic cdr_edge_detect;
  logic cdr_dp_out;
  logic cdr_dm_out;

  // Compile-time CDR implementation identification and NCO-only diagnostics.
  // cdr_impl_nco is 1 when USE_NCO_CDR is defined, otherwise 0.
  // cdr_nco_taps_valid is 1 only when the NCO diagnostic taps are connected.
  // The NCO lock-state encoding follows nco_lock_fsm.sv:
  //   2'b00 = IDLE, 2'b01 = ACQUIRE, 2'b10 = TRACK, 2'b11 = LOSS.
  // These are observation-only signals; they must never drive DUT behavior
  // or be used to generate expected RX data.
  logic       cdr_impl_nco;
  logic       cdr_nco_taps_valid;
  logic       cdr_nco_ce;
  logic       cdr_nco_locked;
  logic [1:0] cdr_nco_lock_state;
  logic [23:0] cdr_nco_phase, cdr_nco_step, cdr_nco_step_nom;
  logic signed [23:0] cdr_nco_phase_adj;
  logic [23:0] cdr_nco_reset_phase;
  logic cdr_nco_acc_reset, cdr_nco_data_strobe, cdr_nco_early_strobe;
  logic cdr_nco_ted_valid, cdr_nco_edge, cdr_nco_dg_enabled;
  logic cdr_nco_sync_dp, cdr_nco_sync_dm;


  // ----------------------------------------------------------
  // HS CDR retimer and speed-mux observations
  //
  // Two-bit line-state vectors use:
  //   [1] = D+
  //   [0] = D-
  // ----------------------------------------------------------

  logic cdr_is_hs;
  logic cdr_hs_en;
  logic cdr_fsls_en;

  logic [1:0] cdr_hs_meta;
  logic [1:0] cdr_hs_ff;
  logic [1:0] cdr_hs_out;
  logic [1:0] cdr_fsls_out;

  logic cdr_hs_strobe;
  logic cdr_fsls_strobe;


  // ----------------------------------------------------------
  // PHY-01 reset / elastic-buffer observations
  // ----------------------------------------------------------

  logic [31:0] phy01_eb_level;
  logic [1:0]  phy01_selected_speed;


  // ----------------------------------------------------------
  // RX drain observations
  // ----------------------------------------------------------

  logic ctrl_drain;
  logic ctrl_sync_search_en;
  logic ctrl_line_j;

endinterface

