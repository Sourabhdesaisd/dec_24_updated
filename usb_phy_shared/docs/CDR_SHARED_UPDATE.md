# Shared USB PHY testbench: NCO LS/FS update

Status: implementation in progress; not an Xcelium-validated or complete regression release. The supplied RTL is unchanged. The RX EOP/idle issue shown in the supplied log remains unresolved. The 106 listed NCO tests are scheduled candidates; all results for this update are NOT RUN.

## Changes from the previously delivered WIP package

* `env/usb_if.sv` and `env/top_tb.sv`: observation-only NCO phase, nominal and effective step, signed phase adjustment, reset, CE, early/data strobes, TED edge/valid, deglitch enable, synchronized D+/D-, lock and state. Non-NCO ties the new NCO-only taps to zero; no new testbench or driver is introduced. The NCO LS/FS scope guard is retained.
* `env/usb_assertions.sv`: integrated checks report UVM errors for CE cadence (FS every core clock; LS once per eight), enabled deglitch, nominal 24-bit step 419430, bounded effective step, NCO phase update/hold/park across pre-edge and post-NBA values, TED edge-to-valid registration, lock/TRACK relationship, strobe/CE and LS/FS early-strobe selection, and synchronized output at the recovery strobe. Reset and a speed-change settling window are handled. These are structural and arithmetic checks, not a proof of full acquisition, recovery, or frequency tracking over USB tolerances.
* `env/usb_coverage.sv`: samples speed versus signed phase adjustment and effective step offset in the existing coverage component; this records activity, not correctness.
* `tests/usb_tests.sv`: existing TX and RX random mixed-speed tests exercise LS/FS only in NCO builds, retaining their LS/FS patterns, packet counts and transitions; non-NCO retains LS/FS/HS. Existing reset/clock test limits its speed sweep to LS/FS only in NCO mode. Test names and underlying drivers/sequence remain shared.
* `tests/usb_fault_tests.sv`: existing reset-transition test exercises LS-to-FS and FS-to-LS in NCO builds; non-NCO keeps all six speed transitions. HS-retimer-internal checks are applied only to the non-NCO implementation; RX packet checking is retained. The first-strobe test retains its non-NCO delay check but checks NCO against the physical first input transition in the middle half of a bit, with one core clock measurement tolerance. This input window is an engineering testbench criterion needing confirmation against the agreed acquisition timing requirement; it is not a quoted numerical USB requirement. The separate NCO sample-count accommodation already present in the supplied source remains, and the packet scoreboard still requires full correct packet completion. Do not interpret 137 matched samples as successful EOP.
* `sim/nco_testcase.f` now includes all 101 ALL/LS_FS entries plus the five MIXED entries in the original regression list. The mixed random tests and CDR reset transition select their own LS/FS configurations; the reserved-speed test checks the FS fallback, rather than separate LS and FS runs. The 12 HS-only entries remain in the unchanged non-NCO list. NCO jobs do not count as passed until actually simulated.
* `docs/CDR_TEST_MATRIX.csv` enumerates all 118 active original regression entries and scheduled configurations. There are 207 expanded NCO jobs because the 101 LS_FS-profile entries run twice and five MIXED entries run once.

The previously delivered WIP Makefile and runner fixes remain: same-name TEST for NCO LS/FS shortcuts, +define+USE_NCO_CDR passed by regression runner, NCO HS guard. Existing source files for two original NCO-specific tests remain in the original project but are not scheduled in the new shared regression and were not added by this update.

## Evidence in the newly supplied Xcelium log

The attached log compiled/elaborated an NCO build of `usb_phy_cdr_random_timing_test`; its +USB_SPEED=0 was the initial configuration. This same randomized scenario selected FS for packet 0. The log reports `PHY19_NOT_QUIESCENT`: `speed=1 phy_speed=1 rx_active=1 rx_valid=0 rx_eop=0 nco_state=00 locked=0 strobe=0 peer_line=10 cdr_sampled_line=00`; scoreboard `[RX_COUNT]` says one packet sent and none received. Two UVM errors were reported. It is evidence for the source and build used in that log, not for the new checker changes.

A likely integration issue is NCO EOP qualification parking the accumulator before the RX datapath receives the final transition to idle, but the log alone does not establish causality. Compare waveforms across raw D+/D-, sync D+/D-, FSM state, acc_reset, early/data strobe, recovered pins, RX `sample_valid`, RX EOP detector, RxActive and scoreboard. Do not suppress RX errors or patch RTL to force a pass. Escalate the confirmed interface mismatch to the designer.

## Existing issues and limitations still requiring action

* The supplied document and RTL differ in input latency used to compute early-strobe thresholds (`LAT_IN=3` at default deglitch width in the document versus `LAT_IN=5` in the active RTL). Confirm intended behavior before asserting numerical thresholds or deciding which side is wrong.
* Existing LS/FS cadence tests use +/-2 core-clock bounds originally written for the non-NCO implementation. Those bounds need a spec-derived audit against LS CE quantization and permitted phase correction; no arbitrary widening was introduced.
* This update checks the accumulator's update equation and frequency-step limits but does not independently prove deglitch filtering under injected glitches, proportional/integral gain, correction polarity, acquisition criteria and actual frequency tracking across all offsets. Existing test scenarios and coverage must be run and augmented if coverage reveals gaps. Full independent NCO reference model and all checker timing assumptions have not been completed.
* A single direct preprocessor choice protects the RTL hierarchy. The scope guard detects a test that enters HS, including cases missed by list classification. Every candidate test's full call chain still requires review for forced or negotiated HS. A guard failure requires classification and a proper LS/FS adaptation, not waiver.
* Some 106 entries may fail because of actual RTL behavior, incomplete checker support, unsupported scenarios, or independent existing testbench issues. No scenario is assumed to pass; no functional regression was run here.
* SimVision and Xcelium are unavailable locally. Python 2 is also unavailable, so the original regression runner cannot be executed natively here.

## Validation done here

* `pyslang` parsed each of the six modified SystemVerilog files under both compile defines with minimal UVM macro stubs: zero syntax errors. This is syntax-only, not a UVM compile or elaboration.
* `pyslang` compiled/elaborated the listed RTL source set for both defines: zero semantic errors and 76 diagnostics classified as warnings per build. This is independent static RTL analysis, not Cadence compilation and not a testbench simulation.
* The Python 2 runner was converted in memory solely for a Python 3 inventory parser check: original 118 entries/301 scheduled jobs; NCO list 106 entries/207 scheduled jobs. This does not validate native Python 2 execution.
* `make -n` shows the NCO single-test command contains the compile define and the NCO regression points to the new list. No DUT PASS is claimed.

## Commands for the user's Xcelium environment

Run from `sim/`:

    make run TEST=usb_phy_rx_test USB_SPEED=0 CDR_IMPL=non_nco SEED=1
    make run TEST=usb_phy_rx_test USB_SPEED=0 CDR_IMPL=nco SEED=1
    make run TEST=usb_phy_rx_test USB_SPEED=1 CDR_IMPL=non_nco SEED=1
    make run TEST=usb_phy_rx_test USB_SPEED=1 CDR_IMPL=nco SEED=1
    make run TEST=usb_phy_cdr_first_strobe_alignment_test USB_SPEED=1 CDR_IMPL=nco SEED=1
    make run TEST=usb_phy_cdr_random_timing_test USB_SPEED=0 CDR_IMPL=nco SEED=1 PACKETS=500
    make run_non_nco_regression
    make run_nco_regression

The random CDR scenario changes between LS and FS internally; USB_SPEED selects its initial configuration only. The Python regression uses Python 2 and `-uvmhome CDNS-1.1d`. Keep separate logs and simulation work libraries when comparing builds. Capture both compile and run status and the UVM/scoreboard summaries. The older `docs/CDR_REVIEW.md` contains useful architecture analysis but its test-list counts and first-strobe commentary predate this update; this document takes precedence.
