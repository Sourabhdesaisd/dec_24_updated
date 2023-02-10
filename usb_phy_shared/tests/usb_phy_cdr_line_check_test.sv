// One simple LS/FS test for the shared CDR and RX path.
// Uses the existing USB peer, RX monitor and scoreboard.
class usb_phy_cdr_line_check_test extends usb_base_test;
  `uvm_component_utils(usb_phy_cdr_line_check_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    usb_packet p;
    byte unsigned payload[$];
    bit [15:0] crc;
    bit finished;
    int before_rx;
    int sop_count;
    int eop_count;

    phase.raise_objection(this);
    initialize();

    if (vif.speed != LS && vif.speed != FS)
      `uvm_fatal("CDR_RX_SPEED", "Run with USB_SPEED=0 (LS) or USB_SPEED=1 (FS)")

    // DATA0 packet: PID C3, payload 10, then CRC16 (low byte first).
    p = usb_packet::type_id::create("cdr_rx_packet");
    p.speed = vif.speed;
    p.sof = 0;
    payload.push_back(8'h10);
    crc = usb_packet_builder::crc16(payload);
    p.data.push_back(8'hc3);
    p.data.push_back(payload[0]);
    p.data.push_back(crc[7:0]);
    p.data.push_back(crc[15:8]);

    before_rx = env.scb.rx_observed.size();
    sop_count = 0;
    eop_count = 0;
    finished = 0;

    `uvm_info("CDR_RX_START", $sformatf(
      "Sending DATA0: payload=10 CRC=%04x speed=%0d CDR=%s",
      crc, vif.speed, vif.cdr_impl_nco ? "NCO" : "NON_NCO"), UVM_LOW)

    // send_rx uses the existing USB peer. The peer adds USB SYNC, NRZI,
    // bit stuffing and the LS/FS EOP (SE0, SE0, J). It also publishes
    // the expected packet to the existing scoreboard.
    fork
      begin : send_packet
        send_rx(p);
        finished = 1;
      end
      begin : observe_rx
        while (!finished) begin
          @(posedge vif.clk);
          if (vif.sie_clk_en === 1'b1 && vif.rx_valid === 1'b1) begin
            if (vif.rx_sop === 1'b1) sop_count++;
            if (vif.rx_eop === 1'b1) eop_count++;
          end
        end
      end
    join

    if (sop_count != 1)
      `uvm_error("CDR_RX_SOP", $sformatf("Expected 1 RX SOP, observed %0d", sop_count))
    if (eop_count != 1)
      `uvm_error("CDR_RX_EOP", $sformatf("Expected 1 RX EOP, observed %0d", eop_count))
    if (env.scb.rx_observed.size() != before_rx + 1)
      `uvm_error("CDR_RX_PACKET", $sformatf(
        "Expected 1 completed RX packet, observed %0d", env.scb.rx_observed.size()-before_rx))
    if (vif.rx_active !== 1'b0 || vif.rx_valid !== 1'b0)
      `uvm_error("CDR_RX_IDLE", $sformatf(
        "RX did not return to idle: RxActive=%b RxValid=%b", vif.rx_active, vif.rx_valid))

    `uvm_info("CDR_RX_SUMMARY", $sformatf(
      "RX SOP=%0d EOP=%0d observed_packets=%0d; see scoreboard and UVM summary",
      sop_count, eop_count, env.scb.rx_observed.size()-before_rx), UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass

