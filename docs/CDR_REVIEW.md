# CDR integration review and work-in-progress handoff

Status: NOT COMPLETE. No new Xcelium compilation or simulation was possible in this environment. The changes are a regression setup repair and runtime scope guard, not a verified implementation of the requested full NCO verification. Existing original NCO-specific classes are retained for compatibility, but the new NCO regression uses the same existing tests in testcase.f and does not schedule those classes. RTL, original sequences, checkers, scoreboard and expected USB results were not altered.

## What was changed

* sim/Makefile: run_nco_ls / run_nco_fs now use TEST rather than hard-coded NCO-only class names. run_nco_regression uses the supplied new list.
* sim/MC_regression.py: the existing runner now passes +define+USE_NCO_CDR when CDR_IMPL=nco. The existing non-NCO path remains the default. The runner requires Python 2, as it did before.
* env/top_tb.sv: NCO builds report $fatal when an active test requests HS or the operating speed becomes HS, preventing an accidental NCO HS run. This guard is compile-time excluded from non-NCO.
* sim/nco_testcase.f: 101 candidate existing tests with original ALL/LS_FS profile, each scheduled LS and FS. It excludes HS-only and MIXED profiles; this is not a claim all candidates are valid or execute only LS/FS, since some test bodies may change speed internally. The HS guard identifies such cases. Do not interpret the list as completed coverage.
* docs/CDR_TEST_MATRIX.csv: all 118 active entries in the original list, original profiles, candidate NCO mapping, all NOT RUN. Original pre-existing NCO-specific tests are not in that inventory. MIXED profiles need individual scenario analysis; exclusion means the user's complete shared-test objective remains unmet.

No source modules were removed. Swap files and generated simulator build caches are omitted from the delivery archive. Supplied simulation logs are historical evidence only, not results of this update.

## RTL architecture and clock contracts

phy_top drives usb_cdr_sel with clk, rst_n, the speed-control FSM's internal speed, and analog D+/D-. It connects its recovered data and recovered_bit_clk to phy_rx_top sample_valid. The RX contract is a same-cycle valid pulse with sampled D+/D- at the 480 MHz clock. RX contains line state / SYNC and EOP detection, RX control, NRZI decoding, bit unstuffing, serial-to-parallel and an elastic buffer to the SIE clock enable domain. TX and speed control remain shared.

usb_cdr_sel uses a preprocessor branch: no define instantiates usb_cdr_top (no_nco_top.sv), +define+USE_NCO_CDR instantiates usb2_cdr_top (nco_top.sv). The inactive instance is preprocessed out; both source sets are in files.f / compile.f. Static inspection indicates one selected instance; elaboration and driver checks are not proven. LS=0, FS=1, HS=2 in the actual RTL package and both implementations; comments in no_nco_ls_fs_top.sv and no_nco_top.sv incorrectly state the reverse for LS/FS. The non-NCO FS/LS core counts 320/40 480-MHz clocks per bit and uses synchronized/deglitched signals and a phase counter; its HS retimer is separately selected. no_nco_top actually assigns the strobe to recovered_clk, contrary to usb_cdr_sel's comment that it is a toggling clock.

The NCO uses 480 MHz input for LS and FS; ce=1 per 8 clocks for LS and 1 per clock for FS, giving OS=40 per bit. The deglitch path feeds transition detection; oversampling, TED, loop filter, 24-bit phase accumulator, sampler and lock FSM are separate blocks. Nominal step=floor(2^24/40)=419430, and the loop adjusts phase and frequency. It restarts on speed change. Lock is internal, not an output port. u_smp forwards synchronized D+/D- during the early strobe and holds their last values otherwise; recovered_bit_clk is gated with ce. These details must be checked in a simulator including event-region timing. The existing environment uses top-level taps, with implementation-specific edge and internal NCO observations. The scoreboard and USB peer model are shared.

## Spec versus supplied RTL

The supplied document describes an HS internal PLL/clock multiplier while this RTL expects its input clock to be 1.92 GHz for HS. This handoff does not test or implement HS NCO. Both agree 480 MHz LS/FS. The document's early-strobe constants use LAT_IN=1+DEGLITCH_W (3 clocks at width 2), while the active nco_top.sv adds two more clocks (LAT_IN=5). Thus the early thresholds and first-strobe timing cannot be assumed identical. Confirm the correct document revision and intended input synchronizer latency with the designer; do not simply adjust the checker to a measured value. Separately the sampler's actual live synchronized D+/D- and early strobe behavior must be compared with the document's description and RX same-cycle interface using a waveform. No RTL change is justified from this review alone.

## Findings from original uploaded simulation logs

Original files under sim/ are archived as supplied; their exact source revision and simulator conditions must be verified before drawing conclusions about the present build.

* FS NCO directed run: first-strobe delay expected 19 clocks, observed 15; 137 recovered samples matched, but zero packets were recorded; RxActive=1, RxValid=0, peer=10, CDR output=00, FSM IDLE and strobe=0. UVM_ERROR count 3.
* LS NCO directed run: expected/observed first delay 159, 137 recovered samples matched, zero packets; RxActive=1, peer=01, CDR output=00, FSM IDLE and strobe=0. UVM_ERROR count 2.
* Existing random timing NCO log likewise shows no stable idle, no completed received packet and output stuck SE0 in the observed final state. The corresponding supplied non-NCO log has zero UVM errors; compare only after confirming same test arguments, source and simulation environment.

The evidence is consistent with the NCO lock FSM entering LOSS on qualified SE0 and stopping strobes before RX observes the EOP-to-J transition, leaving the sampled line at SE0. This is a strong integration hypothesis, not a proven root cause: trace sample_valid, sampled D+/D-, raw D+/D-, EOP detector and RX control around the last bit. The RX contract expects valid strobes for EOP recognition. Do not mask missing EOP, lower packet checks or modify RTL to force a pass; designer must resolve any verified interface contract conflict. The first-strobe test currently subtracts two expected samples in NCO; this must not be used to waive the packet reception/EOP requirements.

## Commands

Run in sim/ with Cadence Xcelium and the installed UVM setup. Examples:

    make run TEST=usb_phy_rx_test USB_SPEED=0 CDR_IMPL=non_nco
    make run TEST=usb_phy_rx_test USB_SPEED=0 CDR_IMPL=nco
    make run TEST=usb_phy_rx_test USB_SPEED=1 CDR_IMPL=non_nco
    make run TEST=usb_phy_rx_test USB_SPEED=1 CDR_IMPL=nco
    make run_non_nco_regression
    make run_nco_regression

Equivalent individual compile/run (use separate work directories or clean between builds):

    xrun -64bit -uvm -sv -timescale 1ps/1fs -f files.f -top top_tb +UVM_TESTNAME=usb_phy_rx_test +USB_SPEED=0 -svseed 1 -access +rwc
    xrun -64bit -uvm -sv -timescale 1ps/1fs +define+USE_NCO_CDR -f files.f -top top_tb +UVM_TESTNAME=usb_phy_rx_test +USB_SPEED=0 -svseed 1 -access +rwc

Repeat with +USB_SPEED=1 for FS. The existing runner sets -uvmhome CDNS-1.1d and requires that installation; make run uses the installed default. No success claimed. Regression results require log checking, not exit code alone.

## SimVision signal guide and expected relationships

At top_tb observe clk, vif.rst_n, vif.speed, dut.speed, analog D+/D-, dut.recovered_bit_clk, dut.d_plus/d_minus and RX sample_valid, line decode, sync/eop, RxActive/RxValid/RxError/RxEop, plus scoreboard counts. In NCO add dut.dut_cdr.u_cdr.ce, rx_s, edge_w, ted_valid, ted_value, phase, step_nom, step_eff, p_adj, i_state, early_strobe, data_strobe, fsm_state, locked, acc_reset and loop_reset. Expect 480 MHz in both modes; LS ce every eight core edges, FS ce every edge; normal stable tracking yields approximately 320 LS or 40 FS core clocks between data samples, with bounded variations from correction. Lock generally needs enough good edges; it is not required before all first data strobes. NCO enters LOSS on qualified SE0; compare actual RX consumption and packet closure through both SE0 bits and the return to J. Capture pre-NBA and post-NBA timing explicitly and check that the same sampled levels are used at sample_valid.

## Remaining work

Compile both branches; audit every candidate test including runtime speed changes and original test profile semantics; add spec-derived NCO checks for CE, phase evolution, frequency correction, early/data strobes, lock and data alignment inside the existing environment; validate assertions and all scoreboard monitors without disabling checks. Resolve the document/RTL latency and EOP contract with the designer, then rerun each applicable original LS/FS case in both modes and all original non-NCO HS tests, saving actual compile and simulation logs and a result matrix. Neither a full RTL correctness proof nor final regression is claimed here.
