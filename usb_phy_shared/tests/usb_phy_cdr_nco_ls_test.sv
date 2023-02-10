// NCO LS CDR directed test.
//
// This test intentionally reuses the existing first-strobe test task so the
// packet stimulus, wire-symbol expectations, and RX scoreboard comparison
// remain the same as the established PHY verification environment.
//
// Required build configuration:
//   +define+USE_NCO_CDR
//   +USB_SPEED=0
//
// Current scope is LS only.  HS is deliberately not exercised here.

class usb_phy_cdr_nco_ls_test extends usb_phy_cdr_first_strobe_alignment_test;
  `uvm_component_utils(usb_phy_cdr_nco_ls_test)

  localparam int NCO_STATE_IDLE    = 2'b00;
  localparam int NCO_STATE_ACQUIRE = 2'b01;
  localparam int NCO_STATE_TRACK   = 2'b10;
  localparam int NCO_STATE_LOSS    = 2'b11;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // The NCO LS/FS configuration must continue to use the nominal 480 MHz
  // PHY clock.  top_tb generates a 2083.333 ps period (approximately).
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
      `uvm_error("NCO_LS_CLK",
        $sformatf("Expected 480 MHz clock period near 2083.333 ps; measured %0.3f ps",
                  period_ps))
    end
    else begin
      `uvm_info("NCO_LS_CLK",
        $sformatf("480 MHz core clock verified: period=%0.3f ps", period_ps),
        UVM_LOW)
    end
  endtask

  // The NCO LS clock-enable must assert once every eight 480 MHz core clocks.
  // Sample at negedge so the combinational CE pulse is observed away from the
  // posedge at which its counter is updated.
  task check_ls_clock_enable();
    int previous_cycle;
    int current_cycle;
    int pulse_count;
    int interval;

    previous_cycle = -1;
    current_cycle  = 0;
    pulse_count    = 0;

    repeat (8 * 24) begin
      @(negedge vif.clk);
      #1fs;

      case (vif.cdr_nco_ce)
        1'b0: begin
          // No CE pulse on this core-clock sample.
        end

        1'b1: begin
          current_cycle = int'(vif.cycle_count);
          if (previous_cycle >= 0) begin
            interval = current_cycle - previous_cycle;
            if (interval != 8) begin
              `uvm_error("NCO_LS_CE_INTERVAL",
                $sformatf("LS CE interval mismatch: expected 8 core clocks, observed %0d",
                          interval))
            end
          end
          previous_cycle = current_cycle;
          pulse_count++;
        end

        default: begin
          `uvm_error("NCO_LS_CE_X", "NCO clock-enable is X/Z")
        end
      endcase
    end

    if (pulse_count < 16) begin
      `uvm_error("NCO_LS_CE_COUNT",
        $sformatf("Insufficient LS CE observations: observed %0d pulses", pulse_count))
    end
    else begin
      `uvm_info("NCO_LS_CE",
        $sformatf("LS CE divider verified: observed %0d pulses at 8-core-clock intervals",
                  pulse_count), UVM_LOW)
    end
  endtask

  // The lock monitor below runs concurrently with the inherited
  // run_first_strobe_case() task.  The inherited task supplies the independent
  // packet expectation and checks every recovered line symbol.

  task run_phase(uvm_phase phase);
    bit saw_idle;
    bit saw_acquire;
    bit saw_track;
    bit saw_loss;
    bit monitor_done;

    phase.raise_objection(this);

`ifndef USE_NCO_CDR
    `uvm_fatal("NCO_LS_BUILD",
      "usb_phy_cdr_nco_ls_test requires compilation with +define+USE_NCO_CDR")
`else
    initialize();

    if (vif.speed !== LS) begin
      `uvm_fatal("NCO_LS_SPEED",
        $sformatf("This test requires +USB_SPEED=0 (LS); received speed=%0d", vif.speed))
    end

    if (vif.phy_speed !== LS) begin
      `uvm_fatal("NCO_LS_PHY_SPEED",
        $sformatf("PHY did not enter LS; observed phy_speed=%0d", vif.phy_speed))
    end

    if (vif.cdr_impl_nco !== 1'b1) begin
      `uvm_fatal("NCO_LS_IMPL", "USE_NCO_CDR is defined but NCO implementation observation is not asserted")
    end

    if (vif.cdr_nco_taps_valid !== 1'b1) begin
      `uvm_fatal("NCO_LS_TAPS", "NCO diagnostic observations are not connected")
    end

    if ((^{vif.cdr_nco_ce, vif.cdr_nco_locked, vif.cdr_nco_lock_state}) === 1'bx) begin
      `uvm_fatal("NCO_LS_TAPS_X", "NCO CE/lock diagnostic observations contain X/Z")
    end

    `uvm_info("NCO_LS_START",
      "Starting NCO LS test: 480 MHz core, OS=40, CE=1/8", UVM_LOW)

    check_480mhz_core_clock();
    check_ls_clock_enable();

    // Capture the lock-state sequence in parallel with the established
    // first-strobe/data-symbol/scoreboard checks.
    monitor_done = 1'b0;
    saw_idle     = 1'b0;
    saw_acquire  = 1'b0;
    saw_track    = 1'b0;
    saw_loss     = 1'b0;

    fork : NCO_LS_PACKET_AND_LOCK
      begin : packet_check
        // This task independently drives a standards-encoded LS packet,
        // verifies the first strobe and every recovered line symbol, and
        // checks that the RX scoreboard observes exactly one matching packet.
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
              `uvm_error("NCO_LS_LOCK_STATE",
                $sformatf("Lock state is unknown or illegal: %b", vif.cdr_nco_lock_state))
            end
          endcase

          if ((vif.cdr_nco_lock_state == NCO_STATE_TRACK) &&
              (vif.cdr_nco_locked !== 1'b1)) begin
            `uvm_error("NCO_LS_LOCK_CONSISTENCY",
              "TRACK state observed without locked=1")
          end
          else if ((vif.cdr_nco_lock_state != NCO_STATE_TRACK) &&
                   (vif.cdr_nco_locked !== 1'b0)) begin
            `uvm_error("NCO_LS_LOCK_CONSISTENCY",
              "locked=1 observed outside TRACK state")
          end

          if ((vif.cdr_nco_lock_state == NCO_STATE_TRACK) &&
              (vif.cdr_nco_locked !== 1'b1)) begin
            `uvm_error("NCO_LS_LOCK_CONSISTENCY",
              "TRACK state observed without locked=1")
          end
          else if ((vif.cdr_nco_lock_state != NCO_STATE_TRACK) &&
                   (vif.cdr_nco_locked !== 1'b0)) begin
            `uvm_error("NCO_LS_LOCK_CONSISTENCY",
              "locked=1 observed outside TRACK state")
          end
        end
      end
    join

    if (!saw_idle)
      `uvm_error("NCO_LS_LOCK_IDLE", "IDLE state was not observed")
    if (!saw_acquire)
      `uvm_error("NCO_LS_LOCK_ACQUIRE", "ACQUIRE state was not observed during packet reception")
    if (!saw_track)
      `uvm_error("NCO_LS_LOCK_TRACK", "TRACK state was not reached during packet reception")
    if (!saw_loss)
      `uvm_error("NCO_LS_LOCK_LOSS", "Qualified LS EOP did not move the CDR into LOSS")

    `uvm_info("NCO_LS_SUMMARY",
      $sformatf("NCO LS complete: IDLE=%0b ACQUIRE=%0b TRACK=%0b LOSS=%0b; core=480 MHz; OS=40; CE=1/8",
                saw_idle, saw_acquire, saw_track, saw_loss), UVM_LOW)
`endif

    phase.drop_objection(this);
  endtask
endclass


