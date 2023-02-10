// PHY top functional-coverage starter, based on the usb_if and usb_env
// supplied in the conversation. See accompanying notes for scope/limits.
`uvm_analysis_imp_decl(_cov_tx)
`uvm_analysis_imp_decl(_cov_rx)
`uvm_analysis_imp_decl(_cov_rx_observed)

class usb_coverage extends uvm_subscriber #(usb_packet);
  `uvm_component_utils(usb_coverage)
  uvm_analysis_imp_cov_tx #(usb_packet, usb_coverage) tx_imp;
  uvm_analysis_imp_cov_rx #(usb_packet, usb_coverage) rx_imp;
  uvm_analysis_imp_cov_rx_observed #(usb_packet, usb_coverage) rx_observed_imp;
  virtual usb_if vif;

  // TX = SIE accepted packet; RX stimulus = peer packet; RX observed = SIE monitor packet.
  // These are transaction observations, not scoreboard PASS indications.
  covergroup packet_cg with function sample(int speed, int direction,
      int length, bit sof, int pattern, int stuffing);
    option.per_instance = 1;
    cp_speed: coverpoint speed { bins ls={0}; bins fs={1}; bins hs={2}; }
    cp_direction: coverpoint direction { bins tx={0}; bins rx_stimulus={1}; bins rx_observed={2}; }
    cp_length: coverpoint length {
      bins one={1}; bins short_packet={[2:16]}; bins medium_packet={[17:64]};
      bins long_packet={[65:256]}; bins large_packet={[257:1027]};
    }
    cp_pattern: coverpoint pattern {
      bins all_zero={0}; bins all_ones={1}; bins bytes_55_or_aa={2}; bins other={3};
    }
    cp_stuff: coverpoint stuffing {
      bins none={0}; bins internal_only={1}; bins trailing_only={2}; bins both={3};
    }
    // SOF is a TX control input in this environment; packet fields alone do
    // not establish a protocol-valid SOF PID or a correct EOP on the wire.
    cp_tx_sof: coverpoint sof iff (direction == 0 && speed == 2) {
      bins normal={0}; bins sof_control={1};
    }
    speed_direction: cross cp_speed, cp_direction;
    speed_length: cross cp_speed, cp_length, cp_direction;
    speed_stuff: cross cp_speed, cp_stuff, cp_direction;
  endgroup

  // Event coverage is sampled on transitions visible on the interface.
  // Neither signal levels nor event counts alone prove timing requirements.
  covergroup control_cg with function sample(int capability, int operating,
      int event_id);
    option.per_instance=1;
    cap: coverpoint capability { bins ls={0}; bins fs={1}; bins hs={2}; }
    op: coverpoint operating { bins ls={0}; bins fs={1}; bins hs={2}; }
    event_kind: coverpoint event_id {
      bins attach={0}; bins detach={1}; bins suspend_entry={2};
      bins suspend_exit={3}; bins idle_assert={4}; bins idle_clear={5};
      bins chirp_start={6}; bins chirp_end={7};
      bins resume_start={8}; bins resume_end={9};
      bins wake_request={10}; bins speed_change={11};
    }
  endgroup

  covergroup test_request_cg with function sample(int operating, bit active,
      int selector);
    option.per_instance=1;
    op: coverpoint operating { bins ls={0}; bins fs={1}; bins hs={2}; }
    valid: coverpoint active { bins inactive={0}; bins active={1}; }
    sel: coverpoint selector {
      bins zero={8'h00}; bins test_j={8'h01}; bins test_k={8'h02};
      bins se0_nak={8'h03}; bins test_packet={8'h04}; bins force_enable={8'h05};
      bins alias_09={8'h09}; bins alias_0c={8'h0c};
      bins alias_c1={8'hc1}; bins alias_fc={8'hfc};
      bins other_reserved={[8'h06:8'h08],[8'h0a:8'h0b],
        [8'h0d:8'hc0],[8'hc2:8'hfb],[8'hfd:8'hff]};
    }
  endgroup

  covergroup rx_event_cg with function sample(int speed, int event_id);
    option.per_instance=1;
    op: coverpoint speed { bins ls={0}; bins fs={1}; bins hs={2}; }
    event_kind: coverpoint event_id {
      bins packet_start={0}; bins packet_end={1}; bins stuff_error={2};
      bins align_error={3}; bins line_error={4}; bins sync_error={5};
      bins bus_reset={6}; bins elastic_overflow={7}; bins general_error={8};
    }
  endgroup

  covergroup reset_cg with function sample(int speed, bit tx_busy, bit rx_busy);
    option.per_instance=1;
    op: coverpoint speed { bins ls={0}; bins fs={1}; bins hs={2}; }
    tx: coverpoint tx_busy;
    rx: coverpoint rx_busy;
    reset_activity: cross op, tx, rx;
  endgroup

  // CDR implementation/speed coverage is restricted to LS and FS for the
  // current NCO bring-up.  HS is intentionally excluded until the clock
  // architecture is confirmed by the RTL designers.
  covergroup cdr_implementation_cg with function sample(int implementation,
                                                          int speed);
    option.per_instance = 1;
    cp_implementation: coverpoint implementation {
      bins non_nco = {0};
      bins nco     = {1};
    }
    cp_speed: coverpoint speed {
      bins ls = {0};
      bins fs = {1};
      ignore_bins hs = {2};
    }
    implementation_x_speed: cross cp_implementation, cp_speed;
  endgroup

  // Lock states are sampled only when real NCO taps are available.  The
  // non-NCO build is not falsely counted as IDLE just because its diagnostic
  // interface defaults to zero.
  covergroup nco_lock_cg with function sample(int speed, int lock_state,
                                               bit locked);
    option.per_instance = 1;
    cp_speed: coverpoint speed {
      bins ls = {0};
      bins fs = {1};
      ignore_bins hs = {2};
    }
    cp_lock_state: coverpoint lock_state {
      bins idle    = {0};
      bins acquire = {1};
      bins track   = {2};
      bins loss    = {3};
    }
    cp_locked: coverpoint locked { bins unlocked = {0}; bins locked = {1}; }
    speed_x_state: cross cp_speed, cp_lock_state;
  endgroup

  // Sample the NCO CE level once per PHY clock.  This records LS's divided
  // CE activity and FS's continuously asserted CE without assuming HS.
  covergroup nco_ce_cg with function sample(int speed, bit ce_value);
    option.per_instance = 1;
    cp_speed: coverpoint speed {
      bins ls = {0};
      bins fs = {1};
      ignore_bins hs = {2};
    }
    cp_ce: coverpoint ce_value { bins inactive = {0}; bins active = {1}; }
    speed_x_ce: cross cp_speed, cp_ce;
  endgroup

  // Recovered-bit strobe interval coverage.  This is coverage only; the
  // independent checker/assertions remain responsible for pass/fail timing.
  // Nominal intervals are 320 PHY clocks in LS and 40 PHY clocks in FS.
  covergroup nco_strobe_interval_cg with function sample(int speed,
                                                          int interval_cycles);
    option.per_instance = 1;
    cp_speed: coverpoint speed {
      bins ls = {0};
      bins fs = {1};
      ignore_bins hs = {2};
    }
    cp_interval: coverpoint interval_cycles {
      bins fs_nominal = {40};
      bins fs_near    = {[38:39], [41:42]};
      bins ls_nominal = {320};
      bins ls_near    = {[318:319], [321:322]};
      bins other      = default;
    }
    speed_x_interval: cross cp_speed, cp_interval;
  endgroup

  // Event coverage only; nonzero corrections are not required in every test.
  covergroup nco_correction_cg with function sample(int speed, int phase_adj,
                                                      int step_offset, bit locked);
    option.per_instance=1;
    cp_speed: coverpoint speed { bins ls={0}; bins fs={1}; }
    cp_phase: coverpoint phase_adj {
      bins negative={[$:-1]}; bins zero={0}; bins positive={[1:$]};
    }
    cp_frequency: coverpoint step_offset {
      bins negative={[$:-1]}; bins zero={0}; bins positive={[1:$]};
    }
    cp_lock: coverpoint locked { bins acquire={0}; bins track={1}; }
    speed_phase: cross cp_speed, cp_phase;
    speed_frequency: cross cp_speed, cp_frequency;
  endgroup

  function new(string n, uvm_component p);
    super.new(n,p);
    tx_imp=new("tx_imp",this); rx_imp=new("rx_imp",this);
    rx_observed_imp=new("rx_observed_imp",this);
    packet_cg=new(); control_cg=new(); test_request_cg=new();
    rx_event_cg=new(); reset_cg=new();
    cdr_implementation_cg=new(); nco_lock_cg=new();
    nco_ce_cg=new(); nco_strobe_interval_cg=new(); nco_correction_cg=new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual usb_if)::get(this,"","vif",vif))
      `uvm_fatal("COV_NOVIF", "usb_coverage has no virtual interface")
  endfunction

  // Classify the entire transaction, rather than only its first byte.
  function int pattern(usb_packet p);
    bit zeros=1, ones=1, alternating=1;
    if (p.data.size()==0) return 3;
    foreach (p.data[i]) begin
      if (p.data[i] != 8'h00) zeros=0;
      if (p.data[i] != 8'hff) ones=0;
      if (p.data[i] != 8'h55 && p.data[i] != 8'haa) alternating=0;
    end
    if (zeros) return 0;
    if (ones) return 1;
    if (alternating) return 2;
    return 3;
  endfunction

  // Count data stuffing after the final SYNC bit; this is a prediction from
  // transaction bytes, not evidence that the DUT encoded/decoded correctly.
  function int stuff_kind(usb_packet p);
    int ones=1; bit internal_stuff=0, trailing_stuff=0;
    foreach(p.data[i]) for(int b=0;b<8;b++) begin
      if(p.data[i][b]) ones++; else ones=0;
      if(ones==6) begin
        if(i==p.data.size()-1 && b==7) trailing_stuff=1;
        else internal_stuff=1;
        ones=0;
      end
    end
    return (internal_stuff ? 1 : 0) + (trailing_stuff ? 2 : 0);
  endfunction
  function void write_cov_tx(usb_packet p);
    if(p != null && p.data.size()>0)
      packet_cg.sample(int'(p.speed),0,p.data.size(),p.sof,pattern(p),stuff_kind(p));
  endfunction
  function void write_cov_rx(usb_packet p);
    if(p != null && p.data.size()>0)
      packet_cg.sample(int'(p.speed),1,p.data.size(),p.sof,pattern(p),stuff_kind(p));
  endfunction
  function void write_cov_rx_observed(usb_packet p);
    if(p != null && p.data.size()>0)
      packet_cg.sample(int'(p.speed),2,p.data.size(),p.sof,pattern(p),stuff_kind(p));
  endfunction
  function void write(usb_packet t); endfunction

  // Sample immediately after positive-edge nonblocking updates; this is event
  // coverage only, not an independent timing or pass/fail checker.
  task run_phase(uvm_phase phase);
    bit armed=0;
    logic prev_rst, prev_connect, prev_susp, prev_idle, prev_chirp, prev_resume;
    logic prev_wakeup, prev_rx_active, prev_stuff, prev_align, prev_line;
    logic prev_sync, prev_bus_reset, prev_overflow, prev_error, prev_underrun;
    logic prev_tm_active, prev_tx_valid; logic [7:0] prev_sel; speed_t prev_speed;
    int cap, op;
    bit cdr_cfg_armed=0;
    bit nco_state_armed=0;
    bit nco_have_strobe=0;
    bit prev_nco_strobe=0;
    logic prev_cdr_impl;
    speed_t prev_cdr_speed;
    logic [1:0] prev_nco_state;
    int nco_strobe_age=0;
    forever begin
      @(posedge vif.clk);
      #0.001; // 1 fs at usb_tb_pkg timescale 1ps/1fs
      if (vif.rst_n !== 1'b1) begin
        cdr_cfg_armed=0;
        nco_state_armed=0;
        nco_have_strobe=0;
        prev_nco_strobe=0;
        nco_strobe_age=0;
      end else begin
        // Record implementation/speed only when both values are known and
        // the active speed is LS or FS.  No HS NCO bin is sampled here.
        if (!$isunknown({vif.cdr_impl_nco, vif.phy_speed}) &&
            (int'(vif.phy_speed) == 0 || int'(vif.phy_speed) == 1)) begin
          if (!cdr_cfg_armed || prev_cdr_impl !== vif.cdr_impl_nco ||
              prev_cdr_speed !== vif.phy_speed) begin
            cdr_implementation_cg.sample(int'(vif.cdr_impl_nco),
                                         int'(vif.phy_speed));
            cdr_cfg_armed=1;
            prev_cdr_impl=vif.cdr_impl_nco;
            prev_cdr_speed=vif.phy_speed;
          end

          if (vif.cdr_impl_nco === 1'b1 &&
              vif.cdr_nco_taps_valid === 1'b1) begin
            nco_ce_cg.sample(int'(vif.phy_speed), vif.cdr_nco_ce);
            if (vif.cdr_nco_ce === 1'b1 && vif.cdr_nco_ted_valid === 1'b1 &&
                !$isunknown({vif.cdr_nco_phase_adj,vif.cdr_nco_step,
                             vif.cdr_nco_step_nom,vif.cdr_nco_locked}))
              nco_correction_cg.sample(int'(vif.phy_speed),
                  int'($signed(vif.cdr_nco_phase_adj)),
                  int'(vif.cdr_nco_step)-int'(vif.cdr_nco_step_nom),
                  vif.cdr_nco_locked);

            if (!$isunknown({vif.cdr_nco_lock_state,
                             vif.cdr_nco_locked})) begin
              if (!nco_state_armed ||
                  prev_nco_state !== vif.cdr_nco_lock_state) begin
                nco_lock_cg.sample(int'(vif.phy_speed),
                                   int'(vif.cdr_nco_lock_state),
                                   vif.cdr_nco_locked);
                prev_nco_state=vif.cdr_nco_lock_state;
                nco_state_armed=1;
              end
            end

            // Count core-clock periods between rising edges of the one-cycle
            // recovered strobe.  This is intentionally not used as an
            // expected-data source or as a functional pass/fail decision.
            if (nco_have_strobe)
              nco_strobe_age++;
            if (vif.cdr_strobe === 1'b1 && !prev_nco_strobe) begin
              if (nco_have_strobe)
                nco_strobe_interval_cg.sample(int'(vif.phy_speed),
                                              nco_strobe_age);
              nco_have_strobe=1;
              nco_strobe_age=0;
            end
            prev_nco_strobe=(vif.cdr_strobe === 1'b1);
          end else begin
            nco_have_strobe=0;
            nco_strobe_age=0;
            prev_nco_strobe=0;
            nco_state_armed=0;
          end
        end else begin
          cdr_cfg_armed=0;
          nco_state_armed=0;
          nco_have_strobe=0;
          prev_nco_strobe=0;
          nco_strobe_age=0;
        end
      end
      if (!armed) begin
        armed=1;
      end else begin
        if (prev_rst===1'b1 && vif.rst_n===1'b0 &&
            !$isunknown({prev_speed,prev_tx_valid,prev_rx_active}))
          reset_cg.sample(int'(prev_speed),prev_tx_valid,prev_rx_active);
        if (vif.rst_n===1'b1 && !$isunknown({vif.speed,vif.phy_speed}) &&
            int'(vif.speed)<=2 && int'(vif.phy_speed)<=2) begin
          cap=int'(vif.speed); op=int'(vif.phy_speed);
          if (prev_connect===0 && vif.connect_en===1) control_cg.sample(cap,op,0);
          if (prev_connect===1 && vif.connect_en===0) control_cg.sample(cap,op,1);
          if (prev_susp===0 && vif.suspended===1) control_cg.sample(cap,op,2);
          if (prev_susp===1 && vif.suspended===0) control_cg.sample(cap,op,3);
          if (prev_idle===0 && vif.bus_idle===1) control_cg.sample(cap,op,4);
          if (prev_idle===1 && vif.bus_idle===0) control_cg.sample(cap,op,5);
          if (prev_chirp===0 && vif.chirp_k_en===1) control_cg.sample(cap,op,6);
          if (prev_chirp===1 && vif.chirp_k_en===0) control_cg.sample(cap,op,7);
          if (prev_resume===0 && vif.resume_k_en===1) control_cg.sample(cap,op,8);
          if (prev_resume===1 && vif.resume_k_en===0) control_cg.sample(cap,op,9);
          if (prev_wakeup===0 && vif.wakeup_req===1) control_cg.sample(cap,op,10);
          if (!$isunknown(prev_speed) && prev_speed!=vif.phy_speed) control_cg.sample(cap,op,11);
          if (!$isunknown({vif.test_mode_active,vif.test_sel}) &&
              ((prev_tm_active!==vif.test_mode_active) || (prev_sel!==vif.test_sel) ||
               (prev_speed!==vif.phy_speed)))
            test_request_cg.sample(op,vif.test_mode_active,int'(vif.test_sel));
          if (prev_rx_active===0 && vif.rx_active===1) rx_event_cg.sample(op,0);
          if (prev_rx_active===1 && vif.rx_active===0) rx_event_cg.sample(op,1);
          if (prev_stuff===0 && vif.rx_stuff_err===1) rx_event_cg.sample(op,2);
          if (prev_align===0 && vif.rx_align_err===1) rx_event_cg.sample(op,3);
          if (prev_line===0 && vif.rx_line_err===1) rx_event_cg.sample(op,4);
          if (prev_sync===0 && vif.rx_sync_err===1) rx_event_cg.sample(op,5);
          if (prev_bus_reset===0 && vif.rx_bus_reset===1) rx_event_cg.sample(op,6);
          if (prev_overflow===0 && vif.rx_eb_overflow===1) rx_event_cg.sample(op,7);
          if (prev_error===0 && vif.rx_error===1) rx_event_cg.sample(op,8);

        end
      end
      prev_rst=vif.rst_n; prev_connect=vif.connect_en; prev_susp=vif.suspended;
      prev_idle=vif.bus_idle; prev_chirp=vif.chirp_k_en; prev_resume=vif.resume_k_en;
      prev_wakeup=vif.wakeup_req; prev_rx_active=vif.rx_active; prev_stuff=vif.rx_stuff_err;
      prev_align=vif.rx_align_err; prev_line=vif.rx_line_err; prev_sync=vif.rx_sync_err;
      prev_bus_reset=vif.rx_bus_reset; prev_overflow=vif.rx_eb_overflow;
      prev_error=vif.rx_error; prev_underrun=vif.tx_underrun; prev_speed=vif.phy_speed;
      prev_tm_active=vif.test_mode_active; prev_sel=vif.test_sel;
      prev_tx_valid=vif.tx_valid;
    end
  endtask
endclass

