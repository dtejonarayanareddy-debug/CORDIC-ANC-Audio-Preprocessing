`timescale 1ns / 1ps
// =============================================================================
// tb_moving_avg_fir.sv - checks the multiplier-less moving average
//   1. impulse response : 8000 -> eight outputs of 1000, then 0
//   2. MovingAvg8_FIR and FIR_Multiplier are bit-identical on random data
// =============================================================================
module tb_moving_avg_fir;
  logic clk = 0, reset = 1, en = 0;
  logic signed [15:0] x;
  logic signed [15:0] y_sh, y_mul;

  MovingAvg8_FIR dut_sh  (.clk(clk), .reset(reset), .en(en), .x_in(x), .y_out(y_sh));
  FIR_Multiplier dut_mul (.clk(clk), .reset(reset), .en(en), .x_in(x), .y_out(y_mul));

  always #5 clk = ~clk;

  integer errors = 0, i, mism = 0;

  task automatic tick(input logic signed [15:0] v);
    x = v;
    @(negedge clk); en = 1;
    @(negedge clk); en = 0;
  endtask

  initial begin
    x = 0;
    repeat (3) @(negedge clk);
    reset = 0;
    // impulse
    tick(16'sd8000);
    if (y_sh !== 16'sd1000) begin errors++; $display("FAIL impulse out[0]=%0d", y_sh); end
    for (i = 1; i < 8; i++) begin
      tick(0);
      if (y_sh !== 16'sd1000) begin errors++; $display("FAIL impulse out[%0d]=%0d", i, y_sh); end
    end
    tick(0);
    if (y_sh !== 16'sd0) begin errors++; $display("FAIL impulse tail=%0d", y_sh); end
    // random equivalence incl. full-scale extremes
    for (i = 0; i < 5000; i++) begin
      tick($signed($urandom_range(0, 65535)));
      if (y_sh !== y_mul) mism++;
    end
    tick(16'sd32767); tick(16'sd32767); tick(-16'sd32768); tick(-16'sd32768);
    if (y_sh !== y_mul) mism++;
    if (mism != 0) begin errors++; $display("FAIL shift-add vs multiplier mismatches: %0d", mism); end
    if (errors == 0) $display("PASS: impulse response correct; shift-add FIR == multiplier FIR (5000+ random samples)");
    else             $display("FAIL: %0d errors", errors);
    $finish;
  end
endmodule
