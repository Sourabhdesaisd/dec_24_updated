//==============================================================================
// usb2_cdr_hs_delay : quarter-UI delay (521 ps) for the HS front end.
//   NOT achievable in plain RTL.  For synthesis, define SYNTHESIS and replace
//   HS_DELAY_520PS with the calibrated delay line / delay macro of your library.
//   Three of these are chained by the oversampler.
//==============================================================================
module usb2_cdr_hs_delay (
    input  wire d_in,
    output wire d_out
);
`ifdef SYNTHESIS
    HS_DELAY_520PS u_dly (.in(d_in), .out(d_out));   // placeholder cell name
`else
    // time literal: the delay is 521 ps whatever the simulator timescale unit is
    // (needs a time precision of 1 ps or finer)
    assign #(521ps) d_out = d_in;
`endif
endmodule

