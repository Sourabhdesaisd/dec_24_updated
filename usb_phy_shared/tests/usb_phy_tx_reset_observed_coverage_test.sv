// PHY-38: observe actual TX reset symbol and SIE phase.
// Include after usb_fault_tests.sv in usb_tb_pkg. Uses the existing
// usb_phy_tx_reset_symbol_test stimulus and recovery checks unchanged.
class usb_phy_tx_reset_observed_coverage_test extends usb_phy_tx_reset_symbol_test;
  `uvm_component_utils(usb_phy_tx_reset_observed_coverage_test)

  covergroup reset_observed_cg with function sample(int speed,int target_kind,int phase_index);
    option.per_instance=1;
    cp_speed: coverpoint speed {bins ls={0}; bins fs={1}; bins hs={2};}
    cp_target: coverpoint target_kind {bins sync={0}; bins data={1}; bins stuffed={2}; bins eop={3};}
    cp_phase: coverpoint phase_index {bins phase_bins[]={[0:7]};}
    speed_target_phase: cross cp_speed,cp_target,cp_phase;
  endgroup

  function new(string name,uvm_component parent);
    super.new(name,parent);
    reset_observed_cg=new();
  endfunction

  task observe_reset_case(int which_case,int capability);
    usb_packet p;
    logic [1:0] symbols[$],expected_line,actual_line;
    longint signed last_enabled_cycle,at_reset_cycle,phase_delta;
    int sync_len,eop_len,target,observed_phase;
    bit monitor_done,captured,valid_at_reset,line_match;
    p=packet(which_case==2 ? 8'hfc : 8'h00);
    p.speed=vif.phy_speed;
    usb_model::encode(p,symbols);
    sync_len=(vif.phy_speed==HS)?32:8;
    eop_len=(vif.phy_speed==HS)?8:3;
    case(which_case)
      0:target=3;
      1:target=sync_len+3;
      2:target=symbols.size()-eop_len-1;
      default:target=symbols.size()-eop_len;
    endcase
    if(target<0 || target>=symbols.size())
      `uvm_fatal("TX_RESET_COV_SETUP","Target is outside encoded frame")
    expected_line=symbols[target];
    last_enabled_cycle=-1; at_reset_cycle=-1; observed_phase=-1;
    monitor_done=0; captured=0; valid_at_reset=0; line_match=0;
    fork
      begin : enable_observer
        while(!monitor_done) begin
          @(posedge vif.clk);
          // cycle_count is sampled before its nonblocking update, just as
          // sie_clk_en is sampled by the RTL at this edge.
          if(vif.rst_n===1'b1 && vif.sie_clk_en===1'b1)
            last_enabled_cycle=longint'(vif.cycle_count);
        end
      end
      begin : reset_observer
        @(negedge vif.rst_n);
        // No delay: observe the TX symbol present when reset is asserted,
        // before asynchronous reset updates can clear the registered pins.
        at_reset_cycle=longint'(vif.cycle_count);
        actual_line={vif.dp,vif.dm};
        valid_at_reset=(vif.tx_valid===1'b1);
        line_match=(actual_line===expected_line);
        if(last_enabled_cycle>=0) begin
          phase_delta=at_reset_cycle-last_enabled_cycle-1;
          if(phase_delta>=0 && phase_delta<8) observed_phase=int'(phase_delta);
        end
        captured=1;
      end
      begin : existing_test
        reset_at_symbol(which_case,capability);
        monitor_done=1;
      end
    join
    if(!captured || observed_phase<0 || !valid_at_reset || !line_match)
      `uvm_error("TX_RESET_COV_OBSERVE",$sformatf("case=%0d captured=%b phase=%0d valid=%b expected=%b observed=%b",which_case,captured,observed_phase,valid_at_reset,expected_line,actual_line))
    else reset_observed_cg.sample(capability,which_case,observed_phase);
    `uvm_info("TX_RESET_COV_RESULT",$sformatf("speed=%0d case=%0d symbol=%0d observed_SIE_phase=%0d valid=%b expected=%b actual=%b",capability,which_case,target,observed_phase,valid_at_reset,expected_line,actual_line),UVM_LOW)
  endtask

  task run_phase(uvm_phase phase);
    int capability;
    phase.raise_objection(this);
    initialize(); capability=int'(vif.speed);
    for(int which_case=0;which_case<4;which_case++)
      observe_reset_case(which_case,capability);
    `uvm_info("TX_RESET_COV_SUMMARY",$sformatf("capability=%0d observed four existing reset-symbol cases",capability),UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass
