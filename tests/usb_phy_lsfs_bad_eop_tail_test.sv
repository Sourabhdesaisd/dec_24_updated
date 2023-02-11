// PHY-17/41: variable SYNC-like tails after LS/FS SE0-to-K EOP fault.
// Include after usb_fault_tests.sv inside usb_tb_pkg. Faulted traffic is
// diagnostic; every case is followed by a scoreboard-checked clean packet.
class usb_phy_lsfs_bad_eop_tail_test extends usb_fault_base;
  `uvm_component_utils(usb_phy_lsfs_bad_eop_tail_test)
  function new(string name,uvm_component parent);
    super.new(name,parent);
  endfunction

  task run_tail(int tail_length);
    usb_packet p;
    logic [1:0] bits[$],j_state,k_state,tail_state;
    int cpb,guard,before_rx;
    cpb=usb_model::clocks_per_bit(vif.speed);
    j_state=usb_model::symbol(vif.speed,1);
    k_state=usb_model::symbol(vif.speed,0);
    p=packet(8'h00,8);
    usb_model::encode(p,bits);
    if(bits.size()<3 || bits[bits.size()-3]!==2'b00 || bits[bits.size()-2]!==2'b00 || bits[bits.size()-1]!==j_state)
      `uvm_fatal("BAD_EOP_TAIL_SETUP","Expected SE0, SE0, J source EOP")
    // Drive the entire packet through its two SE0 symbols, then K rather
    // than J. Hold K until the controller enters the malformed-EOP drain.
    observe_begin();
    for(int i=0;i<bits.size()-1;i++) begin
      @(negedge vif.clk); {vif.analog_dp,vif.analog_dm}=bits[i];
      repeat(cpb-1) @(negedge vif.clk);
    end
    @(negedge vif.clk); {vif.analog_dp,vif.analog_dm}=k_state;
    guard=0;
    while(vif.ctrl_drain!==1'b1 && guard<cpb*8+100) begin
      @(negedge vif.clk); guard++;
    end
    if(vif.ctrl_drain!==1'b1)
      `uvm_fatal("BAD_EOP_TAIL_ENTRY","SE0-to-K did not enter drain")
    if(vif.ctrl_sync_search_en!==1'b0)
      `uvm_error("BAD_EOP_TAIL_SEARCH","SYNC search enabled at drain entry")
    for(int i=0;i<tail_length;i++) begin
      tail_state=((i%2)==0 || i==tail_length-1)?k_state:j_state;
      @(negedge vif.clk); {vif.analog_dp,vif.analog_dm}=tail_state;
      repeat(cpb-1) begin
        @(negedge vif.clk);
        if(vif.ctrl_drain!==1'b1 || vif.ctrl_sync_search_en!==1'b0)
          `uvm_error("BAD_EOP_TAIL_DRAIN",$sformatf("tail_symbol=%0d drain=%b search=%b",i,vif.ctrl_drain,vif.ctrl_sync_search_en))
      end
    end
    @(negedge vif.clk); {vif.analog_dp,vif.analog_dm}=j_state;
    guard=0;
    while(vif.ctrl_drain!==1'b0 && guard<cpb*24+100) begin @(negedge vif.clk); guard++; end
    if(vif.ctrl_drain!==1'b0)
      `uvm_fatal("BAD_EOP_TAIL_REARM","Drain did not clear after J idle")
    observe_end();
    if(!env.sie.mon.saw_line && !env.sie.mon.saw_error)
      `uvm_error("BAD_EOP_TAIL_STATUS","Expected line or aggregate error")
    if(env.sie.mon.fault_active_rises!=1 || vif.rx_active!==1'b0)
      `uvm_error("BAD_EOP_TAIL_GHOST",$sformatf("active_intervals=%0d active=%b",env.sie.mon.fault_active_rises,vif.rx_active))
    before_rx=env.scb.rx_observed.size();
    clean_recovery();
    if(env.scb.rx_observed.size()!=before_rx+1)
      `uvm_error("BAD_EOP_TAIL_RECOVERY","Expected one clean recovery packet")
    `uvm_info("BAD_EOP_TAIL_RESULT",$sformatf("speed=%0d tail_symbols=%0d rearm_clocks=%0d recovery_packets=%0d",vif.speed,tail_length,guard,env.scb.rx_observed.size()-before_rx),UVM_LOW)
  endtask

  task run_phase(uvm_phase phase);
    speed_t capability;
    int tails[$],idx,tmp;
    phase.raise_objection(this);
    initialize(); capability=vif.speed;
    if(capability!=LS && capability!=FS)
      `uvm_fatal("BAD_EOP_TAIL_SCOPE","Run USB_SPEED=0 or 1; HS has different EOP semantics")
    tails.push_back(8); tails.push_back(16); tails.push_back(24); tails.push_back(32);
    for(int i=tails.size()-1;i>0;i--) begin
      idx=$urandom_range(i,0); tmp=tails[i]; tails[i]=tails[idx]; tails[idx]=tmp;
    end
    foreach(tails[i]) begin
      if(vif.speed!==capability || vif.phy_speed!==capability)
        `uvm_fatal("BAD_EOP_TAIL_SPEED","Capability or operating speed changed")
      run_tail(tails[i]);
    end
    `uvm_info("BAD_EOP_TAIL_SUMMARY",$sformatf("speed=%0d tail_lengths=4",capability),UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass
