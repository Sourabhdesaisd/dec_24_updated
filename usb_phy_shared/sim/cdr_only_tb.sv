`timescale 1ps/1fs

// One testbench for either CDR implementation. Run from sim/.
// It checks individual differential samples; it does not verify USB packets/EOP.
module cdr_only_tb;
  localparam int NUM_BITS = 42;
  localparam int FIRST_CHECKED = 12; // Allow transition-based acquisition.

  logic clk = 1'b0;
  logic rstn = 1'b0;
  logic [1:0] speed;
  logic dp, dm;
  wire dp_out, dm_out, recovered_bit_clk;

  int speed_arg;
  int clocks_per_bit;
  int bit_index = -1;
  int sample_count [0:NUM_BITS-1];
  int error_count = 0;
  int checked_10 = 0;
  int checked_01 = 0;
  bit driving = 0;
  logic [1:0] pattern [0:NUM_BITS-1];

  // 480 MHz for LS and FS.
  always #1041.666667 clk = ~clk;

  usb_cdr_sel dut (
    .clk               (clk),
    .rstn              (rstn),
    .speed             (speed),
    .dp                (dp),
    .dm                (dm),
    .dp_out            (dp_out),
    .dm_out            (dm_out),
    .recovered_bit_clk (recovered_bit_clk)
  );

  // Read the values visible at the same core-clock edge used by the RX path.
  // Stimulus changes on the falling edge, avoiding an input race at this edge.
  always @(posedge clk) begin
    if (rstn && driving && bit_index >= FIRST_CHECKED && bit_index < NUM_BITS) begin
      if (recovered_bit_clk === 1'b1) begin
        sample_count[bit_index]++;
        if ({dp_out,dm_out} !== pattern[bit_index]) begin
          error_count++;
          $display("ERROR bit=%0d expected=%b actual=%b time=%0t",
                   bit_index, pattern[bit_index], {dp_out,dm_out}, $time);
        end else begin
          if (pattern[bit_index] == 2'b10) checked_10++;
          if (pattern[bit_index] == 2'b01) checked_01++;
          $display("MATCH bit=%0d input=%b recovered=%b time=%0t",
                   bit_index, pattern[bit_index], {dp_out,dm_out}, $time);
        end
      end else if (recovered_bit_clk !== 1'b0) begin
        error_count++;
        $display("ERROR unknown recovered strobe at time=%0t", $time);
      end
    end
  end

  initial begin
    speed_arg = 1;
    if ($value$plusargs("USB_SPEED=%d", speed_arg)) begin end
    if (speed_arg != 0 && speed_arg != 1)
      $fatal(1, "Only LS=0 and FS=1 are supported");

    speed = speed_arg[1:0];
    clocks_per_bit = (speed_arg == 0) ? 320 : 40;
    // USB idle is 01 at LS and 10 at FS.
    {dp,dm} = (speed_arg == 0) ? 2'b01 : 2'b10;
    foreach (sample_count[i]) sample_count[i] = 0;

    // Alternating transitions let either CDR acquire. Then hold 10 for
    // four consecutive bit times and resume transitions.
    for (int i=0; i<NUM_BITS; i++) begin
      if (i < 32 || i >= 36)
        pattern[i] = (i % 2 == 0) ? 2'b10 : 2'b01;
      else
        pattern[i] = 2'b10;
    end

    $timeformat(-9, 3, " ns", 12);
    $display("CDR-only test: speed=%0d clocks_per_bit=%0d", speed_arg, clocks_per_bit);
`ifdef USE_NCO_CDR
    $display("CDR implementation: NCO");
`else
    $display("CDR implementation: non-NCO");
`endif

    repeat (20) @(negedge clk);
    rstn = 1'b1;
    repeat (40) @(negedge clk);

    driving = 1;
    for (int i=0; i<NUM_BITS; i++) begin
      bit_index = i;
      {dp,dm} = pattern[i];
      repeat (clocks_per_bit) @(negedge clk);
    end
    driving = 0;
    bit_index = -1;

    for (int i=FIRST_CHECKED; i<NUM_BITS; i++) begin
      if (sample_count[i] != 1) begin
        error_count++;
        $display("ERROR bit=%0d input=%b expected 1 recovered sample, got %0d",
                 i, pattern[i], sample_count[i]);
      end
    end
    if (checked_10 == 0 || checked_01 == 0) begin
      error_count++;
      $display("ERROR both 10 and 01 must have matching recovered samples");
    end
    $display("Summary: checked_10=%0d checked_01=%0d errors=%0d",
             checked_10, checked_01, error_count);
    if (error_count != 0)
      $fatal(1, "CDR_ONLY_FAIL: sampled line or strobe count mismatch");
    $display("CDR_ONLY_PASS: 10 and 01 were recovered correctly");
    $finish;
  end
endmodule

