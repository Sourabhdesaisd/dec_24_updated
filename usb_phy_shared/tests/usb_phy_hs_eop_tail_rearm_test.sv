// PHY-17/41: HS valid EOP plus SYNC-like hub tail before idle.
// Include after usb_fault_tests.sv in usb_tb_pkg. Tail is not treated as an
// LS/FS stuff error; the payload is checked by the normal RX scoreboard.
class usb_phy_hs_eop_tail_rearm_test extends usb_fault_base;
  `uvm_component_utils(usb_phy_hs_eop_tail_rearm_test)
  function new(string name,uvm_component parent);
    super.new(name,parent);
  endfunction

  task run_tail(int tail_length);
    usb_packet p;
    logic [1:0] bits[$],tail_state;
    int before_rx,active_rises;
    bit finished,previous_active,bad_status;
    p=packet(8'h55,3); p.speed=HS; p.sof=0;
    usb_model::encode(p,bits);
    // Each eight-symbol tail block contains K J K J K J K K, which looks
    // like SYNC but does not contain an eight-symbol constant HS EOP run.
    for(int i=0;i<tail_length;i++) begin
      tail_state=((i%8)==7 || (i%2)==0)?usb_model::symbol(HS,0):usb_model::symbol(HS,1);
      bits.push_back(tail_state);
    end
    if(vif.rx_active!==1'b0) `uvm_fatal("HS_EOP_TAIL_SETUP","RX was active before case")
    before_rx=env.scb.rx_observed.size();
    env.scb.expected_rx++; env.usb.peer.sent_ap.write(p);
    finished=0; previous_active=0; active_rises=0; bad_status=0;
    `uvm_info("HS_EOP_TAIL_CASE",$sformatf("tail_symbols=%0d",tail_length),UVM_LOW)
    fork
      begin
        @(negedge vif.clk); vif.hs_squelch=0;
        drive_symbols(bits,2083.333333);
        vif.hs_squelch=1;
        repeat(4000) @(negedge vif.clk);
        finished=1;
      end
      begin
        while(!finished) begin
          @(posedge vif.clk);
          if(vif.sie_clk_en===1'b1) begin
            if(vif.rx_active===1'b1 && !previous_active) active_rises++;
            if(vif.rx_active!==1'b0 && vif.rx_active!==1'b1) bad_status=1;
            previous_active=(vif.rx_active===1'b1);
            if(vif.rx_active===1'b1 && (vif.rx_error!==1'b0 || vif.rx_stuff_err!==1'b0 || vif.rx_line_err!==1'b0)) bad_status=1;
          end
        end
      end
    join
    if(active_rises!=1 || bad_status || vif.rx_active!==1'b0 || env.scb.rx_observed.size()!=before_rx+1)
      `uvm_error("HS_EOP_TAIL_PACKET",$sformatf("tail=%0d intervals=%0d bad_status=%b active=%b packets=%0d",tail_length,active_rises,bad_status,vif.rx_active,env.scb.rx_observed.size()-before_rx))
    before_rx=env.scb.rx_observed.size();
    clean_recovery();
    if(env.scb.rx_observed.size()!=before_rx+1)
      `uvm_error("HS_EOP_TAIL_RECOVERY","Expected one clean recovery packet")
    `uvm_info("HS_EOP_TAIL_RESULT",$sformatf("tail_symbols=%0d intervals=%0d recovery_packets=%0d",tail_length,active_rises,env.scb.rx_observed.size()-before_rx),UVM_LOW)
  endtask

  task run_phase(uvm_phase phase);
    phase.raise_objection(this); initialize();
    if(vif.speed!==HS || vif.phy_speed!==HS)
      `uvm_fatal("HS_EOP_TAIL_SCOPE","Run USB_SPEED=2 after HS negotiation")
    for(int tail=0;tail<=20;tail+=4) run_tail(tail);
    `uvm_info("HS_EOP_TAIL_SUMMARY","Completed HS EOP tail lengths 0,4,8,12,16,20",UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass
