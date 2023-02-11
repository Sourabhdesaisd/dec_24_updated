# Designer CDR update: integration and validation status

Status: NOT SIMULATED with the updated RTL in this package. The package incorporates the supplied snippets into the previously delivered shared environment. It is a review and bring-up candidate, not evidence of a passing regression.

## User's log

The log loads an existing Xcelium snapshot and contains no source compilation in the shown invocation. Thus it establishes that a snapshot ran with the reported test and arguments, but does not establish that snapshot's exact source contents. It reproduces the same packet-level failure signature from the earlier log: random packet zero ran at FS, peer line returned to 10, recovered output remained 00, RxActive remained high, and the scoreboard reported one packet sent but none observed. The test chose FS internally despite an initial `USB_SPEED=0`. There were two UVM errors and no completed packet. The UVM warnings and $finish are not proof of success.

## Supplied RTL snippets and changes

* `rtl/nco_sampler.sv`: integrated the designer's registered sampler. `recovered_bit_clk` is registered from the selected internal strobe; `dp_out` and `dm_out` register the synchronized inputs on that same clock edge; `rx_bit_valid` equals the registered clock. This replaces the earlier combinational strobe/data mux and holding registers. RX consumes the registered valid/data on the downstream clock edge. It adds a registered stage and may affect first-strobe and monitor event timing. The copied designer source still includes some older comments describing live output during the strobe; those comments no longer describe the new logic. No assumption is made that this alone fixes EOP.
* `rtl/nco_oversampler.sv`: the provided code matches the existing module's shift-register behavior; no functional change.
* `rtl/nco_sync_deglitch.sv`: the provided code matches the existing synchronizer/deglitch behavior; no functional change.
* `rtl/no_nco_sync_deglitch.sv`: integrated the supplied two-flop-only implementation. In the prior top-level path the wrapper's default `DEGLITCH_W=2` was passed as the non-NCO `DEGLITCH_CNT`; the earlier RTL therefore selected the filter. The new RTL ignores this parameter and has no deglitch filter. This is a material non-NCO behavioral change, including glitch rejection and latency; non-NCO equivalence/preservation cannot be claimed. Verify designer intent and run negative/glitch tests. The duplicate copy of this module in the user message was integrated only once.
* `rtl/no_nco_oversampling.sv`: integrated the supplied `sample_phase - 2` instead of `sample_phase - 1`. With all other phase logic unchanged, the sample-enable condition occurs one 480 MHz clock earlier (approximately 2.083 ns). The external total sampling alignment also changes because of the removed filter.

Only the exact listed modules were supplied; all remaining RTL comes from the existing project. Request the designer's full final RTL revision if additional modules changed; do not infer updates to files not supplied.

## Testbench changes for the designer's sampler

* `env/usb_assertions.sv`: replaced same-cycle recovered-strobe/early-strobe and live-line equality checks with checks after the nonblocking updates against the internal early strobe and synchronized D+/D- sampled before that clock edge. Other NCO CE, accumulator, frequency-range, lock, TED and strobe checks remain. The packet scoreboard and EOP checks are unchanged. Neither line levels nor data are generated from RTL observations.
* `tests/usb_fault_tests.sv`: the established non-NCO first-strobe internal-edge delay is calculated as 160 clocks at LS and 20 clocks at FS (one less than prior 161/21) due to the new `sample_phase - 2` condition. These are static deductions based on the supplied phase counter; they have not been measured in Xcelium. The NCO first-strobe test still measures against the raw input and applies its documented middle-half criterion. Independent agreement on the exact spec criterion is still needed.

The 106 original test classes in the NCO LS/FS list, shared sequences, test names and packet expectations remain as in the previous package. The NCO guard rejects HS. Original NCO-specific source classes are retained from the input but not scheduled in the shared NCO list. The 12 HS-only tests remain in the non-NCO regression. The NCO packet and EOP failures must remain visible; do not reset the DUT or alter the scoreboard to conceal them.

## Static validation

* Compiled/elaborated the listed RTL with pyslang for each preprocessor selection: zero errors, 76 non-error diagnostics in each configuration. This is static analysis, not Xcelium or runtime validation.
* Parsed the six updated testbench files under both defines with stub UVM macros: no syntax errors. This does not prove UVM compatibility, cross-hierarchy elaboration or correct simulation.
* Confirmed one active source module for each of the five supplied module names in the RTL directory. No duplicate supplied `usb_fs_ls_sync_deglitch` was added.
* No simulator was available in this workspace; there are no new compile or simulation PASS results.

## Rebuild and run

From this package's `sim/` directory, deliberately remove the previous Xcelium build snapshot before the first run:

    make clean
    make run TEST=usb_phy_rx_test USB_SPEED=1 CDR_IMPL=nco SEED=1
    make run TEST=usb_phy_cdr_first_strobe_alignment_test USB_SPEED=1 CDR_IMPL=nco SEED=1
    make run TEST=usb_phy_cdr_random_timing_test USB_SPEED=0 CDR_IMPL=nco SEED=1 PACKETS=500

Then repeat the first two tests at `USB_SPEED=0`. Test the non-NCO branch from a clean build:

    make clean
    make run TEST=usb_phy_rx_test USB_SPEED=1 CDR_IMPL=non_nco SEED=1
    make run TEST=usb_phy_cdr_first_strobe_alignment_test USB_SPEED=1 CDR_IMPL=non_nco SEED=1

Repeat at LS. After reviewing the first failures and both speed modes, use `make run_nco_regression` and `make run_non_nco_regression`. Regression runner requires Python 2 and Cadence UVM location CDNS-1.1d as in the original setup. `make clean` removes the local Xcelium snapshot and waves.shm in the sim directory; save any wanted waves first.

Verify the rebuilt compilation log lists `nco_sampler.sv` and new source, and preserve logs with unique names to avoid confusing previous runs. If it still fails, capture raw `dut.analog_d_plus/d_minus`, `dut.dut_cdr.u_cdr.d_p_sync/d_n_sync`, `early_strobe`, `data_strobe`, `ce`, `fsm_state`, `acc_reset`, `locked`, `dut.recovered_bit_clk`, `dut.d_plus/d_minus`, `dut.dut_rx.sample_valid`, `dut.dut_rx` EOP detection, `RxActive`, `RxValid` and `rx_eop` through EOP and idle. Names are rooted at `top_tb` and should be confirmed in SimVision hierarchy.

The remaining hypothesis is that parking the NCO on a qualified SE0 prevents a strobe for the return to J required by the RX EOP consumer. This requires an actual waveform; it is not established by the log. In particular, registering the sampler's outputs may resolve an existing timing race, but cannot be claimed to fix the EOP behavior without a new simulation.
