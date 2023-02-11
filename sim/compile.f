# USB 2.0 PHY UVM build file list
# Run from the sim/ directory.
#
# Both CDR implementations are compiled.  The wrapper in usb_cdr_sel.sv
# selects exactly one implementation at compile time:
#   +define+USE_NCO_CDR  -> NCO CDR
#   no define            -> non-NCO CDR
#
# The present NCO verification scope is LS/FS only.  HS is intentionally
# not enabled by a special clock or a testbench clock override in this list.
# Do not add sources from sim/rtl: that directory contains the legacy RTL
# snapshot and has duplicate top-level module names.

+incdir+../env
+incdir+../sie_agent
+incdir+../usb_agent
+incdir+../tests

# RTL package must precede modules that import usb_phy_pkg.
../rtl/pkg.sv

# Shared clock, timing and control support.
../rtl/usb_clk_div.sv
../rtl/bit_enable.sv
../rtl/usb2_phy_us_tick.sv
../rtl/usb_chirp_det.sv
../rtl/usb2_phy_spd_ctrl.sv

# USB TX datapath.
../rtl/piso.sv
../rtl/bit_stuffer.sv
../rtl/nrzi_encoder.sv
../rtl/tx_data_line_state_converter.sv
../rtl/eop.sv
../rtl/tx_phy_mux.sv
../rtl/test_pkt_gen.sv
../rtl/phy_tx_top.sv

# USB RX datapath.
../rtl/line_state_detector.sv
../rtl/rx_ctrl.sv
../rtl/sync_eop_detector.sv
../rtl/nrzi_decoder.sv
../rtl/bit_unstuffer.sv
../rtl/sipo.sv
../rtl/usb_elbuffer.sv

# Non-NCO CDR implementation.
../rtl/no_nco_sync_deglitch.sv
../rtl/no_nco_edge_detect.sv
../rtl/no_nco_phase_counter.sv
../rtl/no_nco_oversampling.sv
../rtl/no_nco_ls_fs_top.sv
../rtl/no_nco_hs.sv
../rtl/no_nco_top.sv

# NCO CDR implementation.
../rtl/nco_sync_deglitch.sv
../rtl/nco_oversampler.sv
../rtl/nco_error_detection.sv
../rtl/nco_loop_filter.sv
../rtl/nco_phase_acc.sv
../rtl/nco_sampler.sv
../rtl/nco_lock_fsm.sv
../rtl/nco_top.sv

# Common CDR selector and PHY hierarchy.
../rtl/usb_cdr_sel.sv
../rtl/phy_rx_top.sv
../rtl/phy_top.sv

# UVM interface, package, assertions, reference checker and testbench top.
../env/usb_if.sv
../env/usb_tb_pkg.sv
../env/usb_assertions.sv
../env/eb_reference_checker.sv
../env/top_tb.sv

