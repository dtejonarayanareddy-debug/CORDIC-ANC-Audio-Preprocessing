`timescale 1ns / 1ps
// =============================================================================
// tb_cordic_sincos.sv - accuracy of the standalone CORDIC vs $sin/$cos
//   Sweeps 4096 angles (step 16 BAM = 0.088 deg) for one K (parameter K_ITER)
//   and reports max / RMS error in LSB of Q1.15.  Reference = real math.
//   Run:  iverilog -g2012 -P tb_cordic_sincos.K_ITER=12 ...   (see sim/run.sh)
// =============================================================================
module tb_cordic_sincos;
  parameter int K_ITER = 16;
  parameter real TOL_MAX_LSB = 0.0;             // 0 = report only, no pass/fail

  logic clk = 0, reset = 1, start = 0;
  logic [15:0] angle;
  logic busy, done;
  logic signed [15:0] sin_o, cos_o;

  cordic_sincos dut (.clk(clk), .reset(reset), .start(start), .k_i(5'(K_ITER)),
                     .angle_i(angle), .busy(busy), .done(done), .sin_o(sin_o), .cos_o(cos_o));

  always #5 clk = ~clk;                         // 100 MHz

  real pi = 3.14159265358979323846;
  real rs, rc, es, ec, max_e, sum_sq;
  integer a, n, lat, lat_max;

  function real sat(input real v);
    if (v > 32767.0) sat = 32767.0; else if (v < -32768.0) sat = -32768.0; else sat = v;
  endfunction

  initial begin
    max_e = 0; sum_sq = 0; n = 0; lat_max = 0;
    repeat (4) @(posedge clk);
    reset = 0;
    for (a = 0; a < 65536; a = a + 16) begin
      angle = a[15:0];
      @(negedge clk); start = 1;
      @(negedge clk); start = 0;
      lat = 1;
      while (!done) begin @(negedge clk); lat = lat + 1; end
      if (lat > lat_max) lat_max = lat;
      rs = sat($sin(2.0*pi*a/65536.0) * 32768.0);
      rc = sat($cos(2.0*pi*a/65536.0) * 32768.0);
      es = sin_o - rs;  ec = cos_o - rc;
      if (es < 0) es = -es;  if (ec < 0) ec = -ec;
      if (es > max_e) max_e = es;
      if (ec > max_e) max_e = ec;
      sum_sq = sum_sq + es*es + ec*ec;
      n = n + 1;
    end
    $display("CORDIC_SINCOS K=%0d  points=%0d  max_err=%0.1f LSB  rms_err=%0.2f LSB  latency=%0d clk",
             K_ITER, n, max_e, $sqrt(sum_sq/(2.0*n)), lat_max);
    if (TOL_MAX_LSB > 0.0) begin
      if (max_e <= TOL_MAX_LSB) $display("PASS: max error within %0.1f LSB", TOL_MAX_LSB);
      else                      $display("FAIL: max error %0.1f LSB exceeds %0.1f LSB", max_e, TOL_MAX_LSB);
    end
    $finish;
  end
endmodule
