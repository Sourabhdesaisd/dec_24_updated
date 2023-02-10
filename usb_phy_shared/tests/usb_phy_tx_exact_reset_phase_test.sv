// PHY-01/38: reset during an observed TX field at each SIE phase.
// Include after usb_fault_tests.sv in usb_tb_pkg. For HS, one symbol is one
// PHY clock, so select a symbol within the requested field that occurs at
// the requested phase; do not delay beyond a fixed one-clock symbol.
class usb_phy_tx_exact_reset_phase_test extends usb_fault_base;
  `uvm_component_utils(usb_phy_tx_exact_reset_phase_test)
  covergroup reset_cg with function sample(int speed,int target_kind,int phase_index);
    option.per_instance=1;
    cp_speed: coverpoint speed {bins ls={0}; bins fs={1}; bins hs={2};}
    cp_target: coverpoint target_kind {bins sync={0}; bins data={1}; bins stuffed={2}; bins eop={3};}
    cp_phase: coverpoint phase_index {bins phase_bins[]={[0:7]};}
    speed_target_phase: cross cp_speed,cp_target,cp_phase;
  endgroup
  function new(string name,uvm_component parent);
    super.new(name,parent); reset_cg=new();
  endfunction

  task run_case(int kind,int requested_phase,int capability);
    usb_packet p;
    logic [1:0] symbols[$],prev,cur,actual_line;
    int symbol_kind[$];
    int cpb,sync_len,eop_len,ones,idx,ticks,guard,actual_phase;
    int before_tx,before_rx;
    longint signed last_enabled_cycle,delta;
    bit value,monitor_done,reset_seen,source_done,frame_bad;
    cpb=usb_model::clocks_per_bit(vif.phy_speed);
    sync_len=(vif.phy_speed==HS)?32:8;
    eop_len=(vif.phy_speed==HS)?8:3;
    // A long all-one stream provides many stuffed symbols across phases.
    // It is digital PHY stress, not a claim of a legal LS protocol packet.
    p=packet(8'hff,32); p.speed=vif.phy_speed;
    usb_model::encode(p,symbols);
    prev=symbols[sync_len-1]; ones=1;
    foreach(symbols[i]) begin
      if(i<sync_len) symbol_kind.push_back(0);
      else if(i>=symbols.size()-eop_len) symbol_kind.push_back(3);
      else begin
        cur=symbols[i]; value=(cur==prev); prev=cur;
        if(ones==6) begin
          if(value!=0) `uvm_fatal("TX_EXACT_SETUP","Expected stuffed transition missing in source")
          symbol_kind.push_back(2); ones=0;
        end else begin
          symbol_kind.push_back(1);
          if(value) ones++; else ones=0;
        end
      end
    end
    vif.diag_mode=1; env.sie.mon.fault_mode=1;
    last_enabled_cycle=-1; monitor_done=0; reset_seen=0; source_done=0; frame_bad=0;
    actual_phase=-1; actual_line=2'bxx; idx=-1;
    fork
      begin : observe_enable
        while(!monitor_done) begin
          @(posedge vif.clk);
          if(vif.rst_n===1'b1 && vif.sie_clk_en===1'b1)
            last_enabled_cycle=longint'(vif.cycle_count);
        end
      end
      begin : direct_sie_source
        bit interrupted;
        interrupted=0;
        foreach(p.data[i]) begin
          @(negedge vif.clk);
          if(vif.rst_n!==1'b1) begin interrupted=1; break; end
          vif.sie_valid=1; vif.sie_data=p.data[i];
          vif.sie_sop=(i==0); vif.sie_eop=(i==p.data.size()-1); vif.sof=0;
          guard=0;
          do begin
            @(posedge vif.clk); guard++;
            if(vif.rst_n!==1'b1) begin interrupted=1; break; end
            if(guard>500000) `uvm_fatal("TX_EXACT_HANDSHAKE","SIE handshake timed out")
          end while(!(vif.sie_clk_en===1'b1 && vif.sie_ready===1'b1));
          if(interrupted) break;
        end
        @(negedge vif.clk);
        vif.sie_valid=0; vif.sie_sop=0; vif.sie_eop=0;
        source_done=1;
      end
      begin : observe_wire_and_reset
        int wait_start;
        wait_start=0;
        while(vif.tx_valid!==1'b1 && wait_start<500000) begin
          @(negedge vif.clk); wait_start++;
        end
        if(vif.tx_valid!==1'b1) `uvm_fatal("TX_EXACT_START","TX frame did not start")
        ticks=0;
        while(!reset_seen && ticks<symbols.size()*cpb) begin
          idx=ticks/cpb;
          if(vif.tx_valid!==1'b1 || {vif.dp,vif.dm}!==symbols[idx]) begin
            if(!frame_bad)
              `uvm_error("TX_EXACT_WAVE",$sformatf("sample=%0d symbol=%0d expected=%b actual=%b valid=%b",ticks,idx,symbols[idx],{vif.dp,vif.dm},vif.tx_valid))
            frame_bad=1;
          end
          actual_phase=-1;
          if(last_enabled_cycle>=0) begin
            delta=longint'(vif.cycle_count)-last_enabled_cycle-1;
            if(delta>=0 && delta<8) actual_phase=int'(delta);
          end
          if(symbol_kind[idx]==kind && actual_phase==requested_phase) begin
            actual_line={vif.dp,vif.dm};
            // Assert between falling and rising PHY edges while selected
            // wire symbol is held. A half-ns offset remains in an HS bit.
            #500ps;
            if(vif.tx_valid!==1'b1 || {vif.dp,vif.dm}!==symbols[idx])
              `uvm_error("TX_EXACT_EDGE","TX target symbol did not remain valid until reset")
            vif.rst_n=0; reset_seen=1;
            `uvm_info("TX_EXACT_EDGE",$sformatf("speed=%0d kind=%0d symbol=%0d phase=%0d line=%b",capability,kind,idx,actual_phase,actual_line),UVM_LOW)
          end else begin
            @(negedge vif.clk); ticks++;
          end
        end
        if(!reset_seen)
          `uvm_fatal("TX_EXACT_UNREACHABLE",$sformatf("No symbol reached: speed=%0d kind=%0d requested_phase=%0d",capability,kind,requested_phase))
        monitor_done=1;
      end
    join
    if(!source_done || !reset_seen)
      `uvm_fatal("TX_EXACT_INTERNAL","Stimulus did not stop after reset")
    repeat(20) @(negedge vif.clk);
    if(vif.tx_valid!==1'b0 || vif.rx_valid!==1'b0 || vif.rx_active!==1'b0 || vif.rx_error!==1'b0)
      `uvm_error("TX_EXACT_RESET",$sformatf("tx=%b rx_valid=%b active=%b error=%b",vif.tx_valid,vif.rx_valid,vif.rx_active,vif.rx_error))
    configure_speed(capability);
    before_tx=env.scb.tx_observed.size(); before_rx=env.scb.rx_observed.size();
    send_tx(packet(8'h69,3)); send_rx(packet(8'h5a,3));
    if(env.scb.tx_observed.size()!=before_tx+1 || env.scb.rx_observed.size()!=before_rx+1)
      `uvm_error("TX_EXACT_RECOVERY",$sformatf("TX=%0d RX=%0d",env.scb.tx_observed.size()-before_tx,env.scb.rx_observed.size()-before_rx))
    if(!frame_bad && actual_phase==requested_phase)
      reset_cg.sample(capability,kind,actual_phase);
    `uvm_info("TX_EXACT_RESULT",$sformatf("speed=%0d kind=%0d symbol=%0d requested=%0d observed=%0d TX=%0d RX=%0d",capability,kind,idx,requested_phase,actual_phase,env.scb.tx_observed.size()-before_tx,env.scb.rx_observed.size()-before_rx),UVM_LOW)
  endtask

  task run_phase(uvm_phase phase);
    int capability,kind_filter,phase_filter,cases;
    phase.raise_objection(this);
    initialize(); capability=int'(vif.speed);
    kind_filter=-1; phase_filter=-1; cases=0;
    if($value$plusargs("RESET_KIND=%d",kind_filter)) begin end
    if($value$plusargs("RESET_PHASE=%d",phase_filter)) begin end
    if(kind_filter < -1 || kind_filter>3 || phase_filter < -1 || phase_filter>7)
      `uvm_fatal("TX_EXACT_ARGS","RESET_KIND must be 0..3 and RESET_PHASE 0..7")
    for(int kind=0;kind<4;kind++)
      for(int ph=0;ph<8;ph++) begin
        if(kind_filter>=0 && kind_filter!=kind) continue;
        if(phase_filter>=0 && phase_filter!=ph) continue;
        if(vif.speed!==speed_t'(capability) || vif.phy_speed!==speed_t'(capability))
          `uvm_fatal("TX_EXACT_SPEED","Capability or operating speed changed")
        run_case(kind,ph,capability); cases++;
      end
    `uvm_info("TX_EXACT_SUMMARY",$sformatf("capability=%0d cases=%0d",capability,cases),UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass
