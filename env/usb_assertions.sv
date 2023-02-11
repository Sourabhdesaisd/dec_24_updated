// Checks applied only to traffic used by the nominal smoke tests.
module usb_assertions(usb_if vif);
  // Digital J/K never uses SE1 while actively transmitting.
  property no_tx_se1;
    @(negedge vif.clk) disable iff (!vif.rst_n)
      (vif.tx_valid === 1'b1) |-> (!$isunknown({vif.dp,vif.dm}) && {vif.dp,vif.dm} != 2'b11);
  endproperty
  a_no_tx_se1: assert property(no_tx_se1) else $error("USB TX drove SE1 or unknown pins");
  property known_tx_enable;
    @(negedge vif.clk) disable iff (!vif.rst_n) !$isunknown(vif.tx_valid);
  endproperty
  a_known_tx_enable: assert property(known_tx_enable) else $error("USB TX enable is unknown");
  // A byte presented at a stalled enabled edge must remain unchanged until
  // a later enabled handshake. Check every PHY clock while stalled.
  bit pending;
  logic [10:0] held;
  always @(posedge vif.clk or negedge vif.rst_n) begin
    if(!vif.rst_n) begin pending<=0; held<='0; vif.sie_violation_count<=0; end
    else begin
      if(pending && ({vif.sie_valid,vif.sie_data,vif.sie_sop,vif.sie_eop} !== held)) begin
        vif.sie_violation_count <= vif.sie_violation_count+1;
        if(!vif.diag_mode) $error("SIE data/valid/markers changed before an enabled handshake");
      end
      if(vif.sie_clk_en) begin
        if(vif.sie_valid && !vif.sie_ready && !pending) begin
          pending<=1; held<={vif.sie_valid,vif.sie_data,vif.sie_sop,vif.sie_eop};
        end else if(vif.sie_valid && vif.sie_ready) pending<=0;
      end
    end
  end
  // Registered SIE outputs are allowed to update only following an enabled edge.
  property rx_output_hold;
    @(posedge vif.clk) disable iff (!vif.rst_n)
      (!$past(vif.sie_clk_en) && $past(vif.rst_n)) |->
      $stable({vif.data_out,vif.rx_valid,vif.rx_active,vif.rx_error,
               vif.rx_sop,vif.rx_eop,vif.rx_stuff_err,vif.rx_align_err,
               vif.rx_line_err,vif.rx_sync_err,vif.rx_bus_reset,vif.line_state});
  endproperty
  a_rx_output_hold: assert property(rx_output_hold) else $error("RX SIE output changed without enable");
`ifdef USE_NCO_CDR
  // These observations never drive DUT inputs or the packet reference model.
  // Pre-edge values predict post-NBA state: this also catches sampling races.
  int nco_age = 0;
  int nco_cycles = 0;
  int nco_last_ce = -1;
  logic [1:0] nco_prev_speed = 2'b11;
  longint signed nco_sum;
  logic [23:0] expected_phase;
  logic pre_ce, pre_reset, pre_edge, pre_early;
  logic [1:0] pre_sync_line;
  logic [23:0] pre_phase, pre_step, pre_reset_phase;
  logic signed [23:0] pre_adjust;
  logic [1:0] pre_speed;
  always @(posedge vif.clk) begin
    pre_ce = vif.cdr_nco_ce;
    pre_reset = vif.cdr_nco_acc_reset;
    pre_edge = vif.cdr_nco_edge;
    pre_early = vif.cdr_nco_early_strobe;
    pre_sync_line = {vif.cdr_nco_sync_dp,vif.cdr_nco_sync_dm};
    pre_phase = vif.cdr_nco_phase;
    pre_step = vif.cdr_nco_step;
    pre_adjust = vif.cdr_nco_phase_adj;
    pre_reset_phase = vif.cdr_nco_reset_phase;
    pre_speed = vif.phy01_selected_speed;
    if (vif.rst_n !== 1'b1 || pre_speed !== nco_prev_speed ||
        (pre_speed !== 2'b00 && pre_speed !== 2'b01)) begin
      nco_age = 0; nco_cycles = 0; nco_last_ce = -1;
      nco_prev_speed = pre_speed;
    end else begin
      nco_age++;
      nco_cycles++;
      // A speed change can leave a partially completed LS divider period.
      if (nco_age > 16) begin
        if ($isunknown({pre_ce,pre_reset,pre_edge,pre_phase,pre_step,
                        pre_adjust,pre_reset_phase,vif.cdr_nco_ted_valid,
                        vif.cdr_nco_locked,vif.cdr_nco_lock_state}))
          uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_CHECK_X: unknown CDR control or arithmetic signal"));
        if (vif.cdr_nco_step_nom !== 24'd419430)
          uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_STEP_NOM: expected floor(2^24/40), got %0d",vif.cdr_nco_step_nom));
        if (vif.cdr_nco_dg_enabled !== 1'b1)
          uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_DEGLITCH: LS/FS deglitch must be enabled"));
        if (pre_speed == 2'b01 && pre_ce !== 1'b1)
          uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_CE_FS: expected CE every core clock"));
        if (pre_speed == 2'b00 && pre_ce === 1'b1) begin
          if (nco_last_ce >= 0 && nco_cycles-nco_last_ce != 8)
            uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_CE_LS: CE interval is %0d clocks, expected 8",nco_cycles-nco_last_ce));
          nco_last_ce = nco_cycles;
        end
        if (pre_speed == 2'b00 && ((nco_last_ce >= 0 && nco_cycles-nco_last_ce > 8) ||
                                    (nco_last_ce < 0 && nco_age > 32)))
          uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_CE_LS: missing CE pulse"));
        if ((vif.cdr_nco_data_strobe === 1'b1 || vif.cdr_nco_early_strobe === 1'b1) && pre_ce !== 1'b1)
          uvm_pkg::uvm_report_error("NCO_CDR", "NCO_STROBE_CE: internal strobe asserted without CE");
        if (vif.cdr_nco_locked !== (vif.cdr_nco_lock_state == 2'd2))
          uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_LOCK: locked is not aligned with TRACK state"));
        // Limits are the supplied RTL's documented +/-2% LS, +/-0.5% FS.
        if (pre_speed == 2'b00 && (pre_step < 24'd411041 || pre_step > 24'd427819))
          uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_STEP_RANGE: LS effective step %0d out of range",pre_step));
        if (pre_speed == 2'b01 && (pre_step < 24'd417333 || pre_step > 24'd421527))
          uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_STEP_RANGE: FS effective step %0d out of range",pre_step));
        nco_sum = $signed({1'b0,pre_phase}) + $signed({1'b0,pre_step}) + $signed(pre_adjust);
        expected_phase = (nco_sum < 0) ? 24'd0 : nco_sum[23:0];
        #1fs;
        if (vif.rst_n === 1'b1 && vif.phy01_selected_speed === pre_speed) begin
          // Sampler registers valid and synchronized D+/D- together on the
          // core edge. Compare against the values captured before that edge.
          if (vif.cdr_strobe !== pre_early)
            uvm_pkg::uvm_report_error("NCO_CDR", "NCO_REGISTERED_STROBE: output differs from captured early strobe");
          if (pre_early === 1'b1 &&
              {vif.cdr_dp_out,vif.cdr_dm_out} !== pre_sync_line)
            uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_REGISTERED_SAMPLE: expected=%b actual=%b",pre_sync_line,{vif.cdr_dp_out,vif.cdr_dm_out}));
          if (pre_reset && vif.cdr_nco_phase !== pre_reset_phase)
            uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_PHASE_PARK: expected %0d observed %0d",pre_reset_phase,vif.cdr_nco_phase));
          else if (!pre_reset && pre_ce && vif.cdr_nco_phase !== expected_phase)
            uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_PHASE_UPDATE: expected %0d observed %0d",expected_phase,vif.cdr_nco_phase));
          else if (!pre_reset && !pre_ce && vif.cdr_nco_phase !== pre_phase)
            uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_PHASE_HOLD: phase changed without CE"));
          if (pre_ce && vif.cdr_nco_ted_valid !== pre_edge)
            uvm_pkg::uvm_report_error("NCO_CDR", $sformatf("NCO_TED_VALID: expected registered edge=%b actual=%b",pre_edge,vif.cdr_nco_ted_valid));
        end
      end
    end
  end
`endif
endmodule
