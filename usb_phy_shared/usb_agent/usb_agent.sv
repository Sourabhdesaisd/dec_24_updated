// ============================================================
// USB packet sequencer
// ============================================================

class usb_sequencer extends uvm_sequencer #(usb_packet);

  `uvm_component_utils(usb_sequencer)

  function new(string n, uvm_component p);
    super.new(n, p);
  endfunction

endclass


// ============================================================
// USB external peer driver
//
// Drives the PHY's analog receiver inputs:
//
//   vif.analog_dp ? analog_d_plus
//   vif.analog_dm ? analog_d_minus
//
// For the device PHY, this peer represents the transmitting
// host or hub at the digital receiver interface.
// ============================================================

class usb_peer extends uvm_driver #(usb_packet);

  `uvm_component_utils(usb_peer)

  virtual usb_if vif;

  // Sends the expected packet to the scoreboard.
  uvm_analysis_port #(usb_packet) sent_ap;

  // Independent peer transmitter frequency offset.  Set with:
  //   +USB_TX_FREQ_PPM=<signed ppm>
  // Positive values make the peer faster; negative values make it slower.
  // The default is nominal frequency.
  real tx_frequency_offset_ppm;


  // ----------------------------------------------------------
  // Constructor
  // ----------------------------------------------------------

  function new(string n, uvm_component p);

    super.new(n, p);

    sent_ap = new("sent_ap", this);

  endfunction


  // ----------------------------------------------------------
  // Build phase
  // ----------------------------------------------------------

  function void build_phase(uvm_phase phase);

    super.build_phase(phase);

    if (!uvm_config_db#(virtual usb_if)::get(
          this,
          "",
          "vif",
          vif
        )) begin

      `uvm_fatal(
        "NOVIF",
        "USB peer has no virtual interface"
      )

    end

    tx_frequency_offset_ppm = 0.0;
    void'($value$plusargs("USB_TX_FREQ_PPM=%f", tx_frequency_offset_ppm));

    `uvm_info(
      "USB_PEER_TIMING",
      $sformatf("Independent TX frequency offset = %0.3f ppm",
                tx_frequency_offset_ppm),
      UVM_LOW
    )

  endfunction


  // ----------------------------------------------------------
  // Run phase
  // ----------------------------------------------------------

  task run_phase(uvm_phase phase);

    usb_packet p;

    // Each queue entry represents one USB line symbol:
    //
    //   bits[i][1] = D+
    //   bits[i][0] = D-
    logic [1:0] bits[$];

    logic [1:0] idle;

    // Independent transmitter bit period in picoseconds.  This delay is
    // derived from USB nominal bit rate and optional ppm offset, not from
    // the DUT recovered strobe or the number of DUT clock cycles per bit.
    real tx_bit_period_ps;


    forever begin

      // Receive the next packet from the sequencer.
      seq_item_port.get_next_item(p);


      // The existing packet driver expects at least one byte.
      if (p.data.size() == 0) begin

        `uvm_fatal(
          "EMPTY",
          "RX peer packet contains no data bytes"
        )

      end


      // A packet must be driven at the PHY's CURRENT operating
      // speed, not merely at its configured speed capability.
      //
      // In particular, an HS-capable device initially operates
      // at FS until the chirp handshake succeeds.
      if (vif.phy_speed !== p.speed) begin

        `uvm_fatal(
          "PEER_SPEED",
          $sformatf(
            "Cannot drive packet: packet speed=%0d, PHY operating speed=%0d, device capability=%0d",
            p.speed,
            vif.phy_speed,
            vif.speed
          )
        )

      end


      // Convert the packet bytes into USB line symbols.
      //
      // usb_model::encode adds the model's SYNC, encoded data,
      // stuffing and speed-specific EOP.
      usb_model::encode(p, bits);

      tx_bit_period_ps = usb_model::bit_period_ps(
        p.speed,
        tx_frequency_offset_ppm
      );

      if (tx_bit_period_ps <= 0.0) begin
        `uvm_fatal(
          "USB_PEER_PERIOD",
          $sformatf("Invalid transmitter bit period for speed=%0d offset=%0.3f ppm",
                    p.speed, tx_frequency_offset_ppm)
        )
      end


      // Select the line state after the packet.
      //
      // HS idle is represented as SE0 in this digital model.
      // LS/FS idle is the speed-correct J state.
      if (p.speed == HS)
        idle = 2'b00;
      else
        idle = usb_model::symbol(p.speed, 1);


      `uvm_info(
        "USB_PEER",
        $sformatf(
          "Driving RX packet: speed=%0d bytes=%0d symbols=%0d bit_period_ps=%0.3f tx_offset_ppm=%0.3f",
          p.speed,
          p.data.size(),
          bits.size(),
          tx_bit_period_ps,
          tx_frequency_offset_ppm
        ),
        UVM_LOW
      )


      // Publish the expected packet before driving the line.
      sent_ap.write(p);


      // At HS, indicate that an HS signal is present while the
      // peer packet is on the modeled receiver inputs.
      //
      // hs_squelch:
      //   0 = HS signal present
      //   1 = no HS signal
      if (p.speed == HS)
        vif.hs_squelch = 1'b0;


      // Align only the packet launch to a quiet PHY-clock edge.  After the
      // first symbol is launched, every USB bit boundary is generated by a
      // real-time delay from the independent transmitter rate.  No DUT
      // recovered clock or DUT clock-count ratio determines bit duration.
      @(negedge vif.clk);

      foreach (bits[i]) begin

        {vif.analog_dp, vif.analog_dm} = bits[i];

        #(tx_bit_period_ps * 1ps);

      end


      // The encoded symbol queue includes the complete EOP.  Return to the
      // speed-correct J idle immediately after the final symbol duration.
      {vif.analog_dp, vif.analog_dm} = idle;


      // HS packet transmission by the peer has ended.
      if (p.speed == HS)
        vif.hs_squelch = 1'b1;


      // Preserve the existing idle gap: eight independent USB bit times,
      // followed by 32 PHY-clock settling cycles.  The packet's bit timing
      // itself remains independent of the DUT clock.
      #(8.0 * tx_bit_period_ps * 1ps);
      repeat (32)
        @(negedge vif.clk);


      `uvm_info(
        "USB_PEER",
        $sformatf(
          "Completed RX packet: speed=%0d bytes=%0d",
          p.speed,
          p.data.size()
        ),
        UVM_LOW
      )


      // Inform the sequencer that this packet is complete.
      seq_item_port.item_done();

    end

  endtask

endclass


// ============================================================
// DUT TX wire monitor
//
// Observes the actual digital TX outputs:
//
//   vif.dp
//   vif.dm
//   vif.tx_valid
//
// Captured frames are sent to the scoreboard for independent
// decoding and comparison.
// ============================================================

class usb_wire_monitor extends uvm_monitor;

  `uvm_component_utils(usb_wire_monitor)

  virtual usb_if vif;

  uvm_analysis_port #(usb_wire_frame) ap;


  // ----------------------------------------------------------
  // Constructor
  // ----------------------------------------------------------

  function new(string n, uvm_component p);

    super.new(n, p);

    ap = new("ap", this);

  endfunction


  // ----------------------------------------------------------
  // Build phase
  // ----------------------------------------------------------

  function void build_phase(uvm_phase phase);

    super.build_phase(phase);

    if (!uvm_config_db#(virtual usb_if)::get(
          this,
          "",
          "vif",
          vif
        )) begin

      `uvm_fatal(
        "NOVIF",
        "USB wire monitor has no virtual interface"
      )

    end

  endfunction


  // ----------------------------------------------------------
  // Run phase
  // ----------------------------------------------------------

  task run_phase(uvm_phase phase);

    usb_wire_frame f;

    longint unsigned cycle = 0;


    forever begin

      @(negedge vif.clk);

      cycle++;


      // Reset or diagnostic traffic is not collected as a
      // normal packet by this wire monitor.
      if (!vif.rst_n || vif.diag_mode) begin

        f = null;

      end else if (vif.tx_valid === 1'b1) begin

        // Start a new frame when tx_valid first becomes active.
        if (f == null) begin

          f = usb_wire_frame::type_id::create("frame");

          // Record the actual current operating speed.
          f.speed = vif.phy_speed;

          f.start_cycle = cycle;

          `uvm_info(
            "USB_WIRE",
            $sformatf(
              "TX frame started: cycle=%0d operating_speed=%0d",
              cycle,
              f.speed
            ),
            UVM_MEDIUM
          )

        end


        // Save the actual DUT output pins for this PHY clock.
        f.samples.push_back({vif.dp, vif.dm});

        f.end_cycle = cycle;


      end else if (vif.tx_valid === 1'b0) begin

        // The frame ends when the DUT releases tx_valid.
        if (f != null) begin

          `uvm_info(
            "USB_WIRE",
            $sformatf(
              "TX frame completed: start=%0d end=%0d samples=%0d speed=%0d",
              f.start_cycle,
              f.end_cycle,
              f.samples.size(),
              f.speed
            ),
            UVM_MEDIUM
          )

          ap.write(f);

          f = null;

        end

      end else begin

        `uvm_error(
          "TX_X",
          "DUT tx_valid is unknown"
        )

      end

    end

  endtask

endclass


// ============================================================
// USB agent
// ============================================================

class usb_agent extends uvm_agent;

  `uvm_component_utils(usb_agent)

  usb_sequencer    sqr;
  usb_peer         peer;
  usb_wire_monitor mon;


  // ----------------------------------------------------------
  // Constructor
  // ----------------------------------------------------------

  function new(string n, uvm_component p);

    super.new(n, p);

  endfunction


  // ----------------------------------------------------------
  // Build phase
  // ----------------------------------------------------------

  function void build_phase(uvm_phase phase);

    super.build_phase(phase);

    sqr  = usb_sequencer::type_id::create("sqr", this);
    peer = usb_peer::type_id::create("peer", this);
    mon  = usb_wire_monitor::type_id::create("mon", this);

  endfunction


  // ----------------------------------------------------------
  // Connect phase
  // ----------------------------------------------------------

  function void connect_phase(uvm_phase phase);

    super.connect_phase(phase);

    peer.seq_item_port.connect(sqr.seq_item_export);

  endfunction

endclass

