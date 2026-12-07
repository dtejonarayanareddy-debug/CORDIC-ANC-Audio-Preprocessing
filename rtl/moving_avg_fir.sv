// =============================================================================
// moving_avg_fir.sv - 8-tap moving-average FIR, MULTIPLIER-LESS
//
//   y[n] = (1/8) * sum_{i=0..7} x[n-i]
//
//   * 8-sample shift register (x[n] .. x[n-7])
//   * 7 adders (adder tree), division by 8 is an arithmetic right shift by 3
//   * only adders, registers and a shifter - no multiplier
//   * updates only when `en` (sample strobe) is high; output is registered
// =============================================================================
module MovingAvg8_FIR #(
  parameter int W = 16
)(
  input  logic                clk,
  input  logic                reset,           // synchronous, active high
  input  logic                en,              // sample strobe
  input  logic signed [W-1:0] x_in,
  output logic signed [W-1:0] y_out
);
  logic signed [W-1:0] sr [0:6];               // x[n-1] .. x[n-7]
  logic signed [W+2:0] sum;                    // 8 x W-bit values -> W+3 bits

  always_comb begin
    sum = (W+3)'(x_in);
    for (int i = 0; i < 7; i++)
      sum = sum + (W+3)'(sr[i]);               // 7 additions
  end

  always_ff @(posedge clk) begin
    if (reset) begin
      for (int i = 0; i < 7; i++) sr[i] <= '0;
      y_out <= '0;
    end else if (en) begin
      sr[0] <= x_in;
      for (int i = 1; i < 7; i++) sr[i] <= sr[i-1];
      y_out <= W'(sum >>> 3);                  // divide by 8
    end
  end
endmodule
