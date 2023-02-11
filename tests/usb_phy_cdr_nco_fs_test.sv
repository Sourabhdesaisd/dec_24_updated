// NCO FS CDR directed test.
//
// Uses the common first-strobe test and independent real-time USB peer model.
// The inherited checker selects the NCO-specific first-strobe expectation
// from vif.cdr_impl_nco.  Expected RX symbols and packets remain independent
// of all DUT internal NCO signals.
//
// Required build configuration:
//   +define+USE_NCO_CDR
//   +USB_SPEED=1
//
// Current NCO verification scope is LS/FS.  HS is intentionally not tested.

class usb_phy_cdr_nco_fs_test extends usb_phy_cdr_first_strobe_alignment_test;
  `uvm_component_utils(usb_phy_cdr_nco_fs_test)

  localparam int NCO_STATE_IDLE    = 2'b00;
  localparam int NCO_STATE_ACQUIRE = 2'b01;
  localparam int NCO_STATE_TRACK   = 2'b10;
  localparam int NCO_STATE_LOSS    = 2'b11;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task check_480mhz_core_clock();
    realtime t0;
    realtime t1;
    realtime period_ps;

    @(posedge vif.clk);
    t0 = $realtime;
    @(posedge vif.clk);
    t1 = $realtime;
    period_ps = t1 - t0;

    if ((period_ps < 2082.0) || (period_ps > 2085.0)) begin
      `uvm_error("NCO_FS_CLK",
        $sformatf("Expected 480 MHz core clock period near 2083.333 ps; measured %0.3f ps",
                  period_ps))
    end
    else begin
      `uvm_info("NCO_FS_CLK",
        $sformatf("480 MHz core clock verified: period=%0.3f ps", period_ps),
        UVM_LOW)
    end
  endtask

  // FS CE is expected to remain asserted on every core-clock sample.
  task check_fs_clock_enable();
    int samples;

    samples = 0;
    repeat (32) begin
      @(negedge vif.clk);
      #1fs;
      if (vif.cdr_nco_ce !== 1'b1) begin
        `uvm_error("NCO_FS_CE",
          $sformatf("FS CE must be high every core cycle; observed %b at sample %0d",
                    vif.cdr_nco_ce, samples))
      end
      samples++;
    end

    if (samples != 32)
      `uvm_error("NCO_FS_CE_COUNT",
        $sformatf("Expected 32 CE samples, collected %0d", samples))
    else
      `uvm_info("NCO_FS_CE",
        "FS CE verified high on all 32 consecutive core-clock samples", UVM_LOW)
  endtask

  task run_phase(uvm_phase phase);
    bit saw_idle;
    bit saw_acquire;
    bit saw_track;
    bit saw_loss;
    bit monitor_done;

    phase.raise_objection(this);

`ifndef USE_NCO_CDR
    `uvm_fatal("NCO_FS_BUILD",
      "usb_phy_cdr_nco_fs_test requires compilation with +define+USE_NCO_CDR")
`else
    initialize();

    if (vif.speed !== FS) begin
      `uvm_fatal("NCO_FS_SPEED",
        $sformatf("This test requires +USB_SPEED=1 (FS); received speed=%0d", vif.speed))
    end

    if (vif.phy_speed !== FS) begin
      `uvm_fatal("NCO_FS_PHY_SPEED",
        $sformatf("PHY did not enter FS; observed phy_speed=%0d", vif.phy_speed))
    end

    if (vif.cdr_impl_nco !== 1'b1)
      `uvm_fatal("NCO_FS_IMPL",
        "USE_NCO_CDR is defined but NCO implementation observation is not asserted")

    if (vif.cdr_nco_taps_valid !== 1'b1)
      `uvm_fatal("NCO_FS_TAPS", "NCO diagnostic observations are not connected")

    if ($isunknown({vif.cdr_nco_ce, vif.cdr_nco_locked, vif.cdr_nco_lock_state}))
      `uvm_fatal("NCO_FS_TAPS_X", "NCO CE/lock diagnostic observations contain X/Z")

    `uvm_info("NCO_FS_START",
      "Starting NCO FS test: 480 MHz core, OS=40, CE=every core cycle", UVM_LOW)

    check_480mhz_core_clock();
    check_fs_clock_enable();

    monitor_done = 1'b0;
    saw_idle     = 1'b0;
    saw_acquire  = 1'b0;
    saw_track    = 1'b0;
    saw_loss     = 1'b0;

    fork : NCO_FS_PACKET_AND_LOCK
      begin : packet_check
        // Existing reference packet, line-symbol checker and RX scoreboard
        // are reused unchanged.  The helper chooses the NCO timing contract.
        run_first_strobe_case(0.0);
        monitor_done = 1'b1;
      end

      begin : lock_monitor
        while (!monitor_done) begin
          @(negedge vif.clk);
          #1fs;

          case (vif.cdr_nco_lock_state)
            NCO_STATE_IDLE:    saw_idle    = 1'b1;
            NCO_STATE_ACQUIRE: saw_acquire = 1'b1;
            NCO_STATE_TRACK:   saw_track   = 1'b1;
            NCO_STATE_LOSS:    saw_loss    = 1'b1;
            default: begin
              `uvm_error("NCO_FS_LOCK_STATE",
                $sformatf("Lock state is unknown or illegal: %b", vif.cdr_nco_lock_state))
            end
          endcase

          if ((vif.cdr_nco_lock_state == NCO_STATE_TRACK) &&
              (vif.cdr_nco_locked !== 1'b1)) begin
            `uvm_error("NCO_FS_LOCK_CONSISTENCY",
              "TRACK state observed without locked=1")
          end
          else if ((vif.cdr_nco_lock_state != NCO_STATE_TRACK) &&
                   (vif.cdr_nco_locked !== 1'b0)) begin
            `uvm_error("NCO_FS_LOCK_CONSISTENCY",
              "locked=1 observed outside TRACK state")
          end
        end
      end
    join

    if (!saw_idle)
      `uvm_error("NCO_FS_LOCK_IDLE", "IDLE state was not observed")
    if (!saw_acquire)
      `uvm_error("NCO_FS_LOCK_ACQUIRE", "ACQUIRE state was not observed during packet reception")
    if (!saw_track)
      `uvm_error("NCO_FS_LOCK_TRACK", "TRACK state was not reached during packet reception")
    if (!saw_loss)
      `uvm_error("NCO_FS_LOCK_LOSS", "Qualified FS EOP did not move the CDR into LOSS")

    `uvm_info("NCO_FS_SUMMARY",
      $sformatf("NCO FS complete: IDLE=%0b ACQUIRE=%0b TRACK=%0b LOSS=%0b; core=480 MHz; OS=40; CE=1/1",
                saw_idle, saw_acquire, saw_track, saw_loss), UVM_LOW)
`endif

    phase.drop_objection(this);
  endtask
endclass

