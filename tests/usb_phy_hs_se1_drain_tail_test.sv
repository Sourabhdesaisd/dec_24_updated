// PHY-17/41: HS SE1 fault followed by varying SYNC-like tails and idle.
// Include after usb_fault_tests.sv in usb_tb_pkg. This is separate from the
// HS identical-symbol EOP delimiter, which is not an LS/FS stuff error.
class usb_phy_hs_se1_drain_tail_test extends usb_fault_base;
  `uvm_component_utils(usb_phy_hs_se1_drain_tail_test)
  function new(string name,uvm_component parent);
    super.new(name,parent);
  endfunction

  task run_case(int position,int tail_length);
    usb_packet p;
    logic [1:0] bits[$],tail_state;
    int prefix_len,guard,before_rx;
    p=packet(8'h00,8); p.speed=HS;
    usb_model::encode(p,bits);
    case(position)
      0:prefix_len=32+4;
      1:prefix_len=32+28;
      default:prefix_len=32+60;
    endcase
    if(prefix_len>=bits.size()-8)
      `uvm_fatal("HS_SE1_TAIL_SETUP","Prefix exceeds data field")
    `uvm_info("HS_SE1_TAIL_CASE",$sformatf("position=%0d prefix_symbols=%0d tail_symbols=%0d",position,prefix_len,tail_length),UVM_LOW)
    observe_begin();
    @(negedge vif.clk); vif.hs_squelch=0;
    for(int i=0;i<prefix_len;i++) begin
      @(negedge vif.clk); {vif.analog_dp,vif.analog_dm}=bits[i];
    end
    @(negedge vif.clk); {vif.analog_dp,vif.analog_dm}=2'b11;
    guard=0;
    while(vif.ctrl_drain!==1'b1 && guard<128) begin @(negedge vif.clk); guard++; end
    if(vif.ctrl_drain!==1'b1)
      `uvm_fatal("HS_SE1_TAIL_ENTRY","HS SE1 did not enter RX drain")
    if(vif.ctrl_sync_search_en!==1'b0)
      `uvm_error("HS_SE1_TAIL_SEARCH","SYNC search enabled at drain entry")
    // An alternating tail has no HS EOP-length constant run. End on K;
    // SE0 is driven only after the tail to signal HS idle and rearm.
    for(int i=0;i<tail_length;i++) begin
      tail_state=((i%2)==0 || i==tail_length-1)?usb_model::symbol(HS,0):usb_model::symbol(HS,1);
      @(negedge vif.clk); {vif.analog_dp,vif.analog_dm}=tail_state;
      if(vif.ctrl_drain!==1'b1 || vif.ctrl_sync_search_en!==1'b0)
        `uvm_error("HS_SE1_TAIL_DRAIN",$sformatf("symbol=%0d drain=%b search=%b",i,vif.ctrl_drain,vif.ctrl_sync_search_en))
    end
    @(negedge vif.clk); {vif.analog_dp,vif.analog_dm}=2'b00; vif.hs_squelch=1;
    guard=0;
    while(vif.ctrl_drain!==1'b0 && guard<128) begin @(negedge vif.clk); guard++; end
    if(vif.ctrl_drain!==1'b0)
      `uvm_fatal("HS_SE1_TAIL_REARM","Drain failed to clear after HS idle")
    observe_end();
    if(!env.sie.mon.saw_line && !env.sie.mon.saw_error)
      `uvm_error("HS_SE1_TAIL_STATUS","Expected line or aggregate error")
    if(env.sie.mon.fault_active_rises!=1 || vif.rx_active!==1'b0)
      `uvm_error("HS_SE1_TAIL_GHOST",$sformatf("active_intervals=%0d active=%b",env.sie.mon.fault_active_rises,vif.rx_active))
    before_rx=env.scb.rx_observed.size();
    clean_recovery();
    if(env.scb.rx_observed.size()!=before_rx+1)
      `uvm_error("HS_SE1_TAIL_RECOVERY","Expected one clean recovery packet")
    `uvm_info("HS_SE1_TAIL_RESULT",$sformatf("position=%0d tail_symbols=%0d idle_to_rearm_clocks=%0d recovery_packets=%0d",position,tail_length,guard,env.scb.rx_observed.size()-before_rx),UVM_LOW)
  endtask

  task run_phase(uvm_phase phase);
    int cases[$],idx,tmp,item;
    phase.raise_objection(this);
    initialize();
    if(vif.speed!==HS || vif.phy_speed!==HS)
      `uvm_fatal("HS_SE1_TAIL_SCOPE","Run with USB_SPEED=2 after HS negotiation")
    for(int pos=0;pos<3;pos++) for(int len=0;len<4;len++) cases.push_back(pos*4+len);
    for(int i=cases.size()-1;i>0;i--) begin idx=$urandom_range(i,0); tmp=cases[i]; cases[i]=cases[idx]; cases[idx]=tmp; end
    foreach(cases[i]) begin
      if(vif.speed!==HS || vif.phy_speed!==HS)
        `uvm_fatal("HS_SE1_TAIL_SPEED","HS capability or active speed changed")
      item=cases[i]; run_case(item/4,8*(1+(item%4)));
    end
    `uvm_info("HS_SE1_TAIL_SUMMARY",$sformatf("positions=3 tail_lengths=4 cases=%0d",cases.size()),UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass
