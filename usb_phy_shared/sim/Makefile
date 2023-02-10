# USB 2.0 PHY UVM simulation Makefile
# Run from the sim/ directory.
#
# CDR_IMPL=non_nco : compile the existing non-NCO CDR (default)
# CDR_IMPL=nco     : compile the NCO CDR using USE_NCO_CDR
#
# Current NCO directed regression scope: LS and FS only.
# HS NCO is intentionally not enabled by the targets below.

XRUN       ?= xrun
PYTHON2    ?= python2
TEST       ?= usb_phy_tx_test
USB_SPEED  ?= 1
SEED       ?= 1
PACKETS    ?= 500
CDR_IMPL   ?= non_nco
XRUN_FLAGS ?=
LOG        ?= $(TEST)_$(CDR_IMPL)_speed$(USB_SPEED)_seed$(SEED).log
EB_LOG     ?= eb_model.log

ifeq ($(CDR_IMPL),nco)
CDR_SELECT_FLAGS := +define+USE_NCO_CDR
ifneq ($(filter $(USB_SPEED),0 1),$(USB_SPEED))
$(error NCO verification is currently limited to LS (USB_SPEED=0) and FS (USB_SPEED=1); HS is excluded)
endif
else ifeq ($(CDR_IMPL),non_nco)
CDR_SELECT_FLAGS :=
else
$(error Unsupported CDR_IMPL='$(CDR_IMPL)'. Use CDR_IMPL=nco or CDR_IMPL=non_nco)
endif

# Do not let a manual XRUN_FLAGS define select NCO while the report/log name
# says non_nco. Use CDR_IMPL=nco so compile selection and run metadata agree.
ifneq ($(findstring +define+USE_NCO_CDR,$(XRUN_FLAGS)),)
ifneq ($(CDR_IMPL),nco)
$(error Do not pass USE_NCO_CDR through XRUN_FLAGS; use CDR_IMPL=nco)
endif
endif

.PHONY: run run_nco_ls run_nco_fs run_non_nco_ls run_non_nco_fs \
        run_nco_regression run_non_nco_regression run_both_regression clean eb_unit eb_model eb_sweep cdr_unit

# Generic run. The implementation define is passed to Xcelium at compile time.
run:
	$(XRUN) -64bit -uvm -sv -timescale 1ps/1fs $(CDR_SELECT_FLAGS) -f files.f -top top_tb \
	  +UVM_TESTNAME=$(TEST) +USB_SPEED=$(USB_SPEED) +PACKETS=$(PACKETS) \
	  -svseed $(SEED) -access +rwc $(XRUN_FLAGS) -l $(LOG)
	./check_log.sh $(LOG) UVM

# Run the same selected test in either implementation.
run_nco_ls:
	$(MAKE) run CDR_IMPL=nco TEST=$(TEST) USB_SPEED=0

run_nco_fs:
	$(MAKE) run CDR_IMPL=nco TEST=$(TEST) USB_SPEED=1

# Both regression modes use the same LS/FS-only inventory.
run_nco_regression:
	CDR_IMPL=nco $(PYTHON2) MC_regression.py testcase.f 0

# Existing non-NCO tests/regression remain selected explicitly.
run_non_nco_regression:
	CDR_IMPL=non_nco $(PYTHON2) MC_regression.py testcase.f 0

# One command, two compile-time selections. Run NCO even if non-NCO fails;
# return a failure if either complete regression fails.
run_both_regression:
	@non_nco_status=0; nco_status=0; \
	  echo "Starting non-NCO LS/FS regression"; \
	  $(MAKE) run_non_nco_regression CDR_IMPL=non_nco || non_nco_status=$$?; \
	  echo "Starting NCO LS/FS regression"; \
	  $(MAKE) run_nco_regression CDR_IMPL=nco || nco_status=$$?; \
	  echo "Non-NCO regression exit status: $$non_nco_status"; \
	  echo "NCO regression exit status: $$nco_status"; \
	  test $$non_nco_status -eq 0 && test $$nco_status -eq 0

# Explicit non-NCO LS/FS entry points; default behavior remains non-NCO.
run_non_nco_ls:
	$(MAKE) run CDR_IMPL=non_nco TEST=$(TEST) USB_SPEED=0

run_non_nco_fs:
	$(MAKE) run CDR_IMPL=non_nco TEST=$(TEST) USB_SPEED=1

eb_unit:
	$(XRUN) -64bit -sv -timescale 1ps/1fs ../rtl/usb_elbuffer.sv ../unit/eb_overflow_tb.sv -top eb_overflow_tb -l eb_unit.log
	./check_log.sh eb_unit.log EB_OVERFLOW_UNIT_PASS

eb_model:
	$(XRUN) -64bit -sv ../rtl/usb_elbuffer.sv ../unit/eb_model_tb.sv -top eb_model_tb $(XRUN_FLAGS) -l $(EB_LOG)
	./check_log.sh $(EB_LOG) EB_MODEL_UNIT_PASS

eb_sweep:
	@set -e; for depth in 8 16 32; do \
	  for prefill in 1 2 4; do \
	    if [ $$prefill -lt $$((depth - 1)) ]; then \
	      $(MAKE) eb_model XRUN_FLAGS="+define+EB_TEST_DEPTH=$$depth +define+EB_TEST_PREFILL=$$prefill" EB_LOG="eb_model_depth$${depth}_prefill$${prefill}.log"; \
	    fi; \
	  done; \
	done

# Legacy unit target retained unchanged. It refers to the legacy CDR unit RTL
# names and must not be used as evidence for the new NCO top-level regression.
cdr_unit:
	$(XRUN) -64bit -sv ../rtl/pkg.sv ../rtl/bit_enable.sv ../rtl/phase_acc.sv ../rtl/over.sv ../rtl/sync_deglitch.sv ../rtl/ls_fs_top.sv ../rtl/hs.sv ../rtl/top_ls_fs_hs.sv ../unit/cdr_v8_tb.sv -top cdr_v8_tb -l cdr_unit.log
	./check_log.sh cdr_unit.log CDR_V8_UNIT_PASS

clean:
	rm -rf xcelium.d xrun.log xrun.history xrun.key waves.shm



