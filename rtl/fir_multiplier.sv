// =============================================================================
// fir_multiplier.sv - 8-tap FIR using real multipliers (BASELINE)
//
//   y[n] = (sum_{i=0..7} h * x[n-i]) >>> 15,  h = 4096 (= 0.125 in Q1.15)
//
//   Same function as MovingAvg8_FIR, but built the "standard" way with eight
//   `*` operators (each infers a DSP block on FPGA).  With h = 4096 the result
//   is bit-identical to MovingAvg8_FIR, so any difference seen at system level
//   comes from the other blocks, not from this one.
// =============================================================================
module FIR_Multiplier #(
  parameter logic signed [15:0] COEFF = 16'sd4096
)(
  input  logic               clk,
  input  logic               reset,            // synchronous, active high
  input  logic               en,               // sample strobe
  input  logic signed [15:0] x_in,
  output logic signed [15:0] y_out
);
  logic signed [15:0] sr [0:6];
  logic signed [31:0] p [0:7];
  logic signed [34:0] sum;

  always_comb begin
    p[0] = x_in * COEFF;
    for (int i = 0; i < 7; i++) p[i+1] = sr[i] * COEFF;
    sum = '0;
    for (int i = 0; i < 8; i++) sum = sum + 35'(p[i]);
  end

  always_ff @(posedge clk) begin
    if (reset) begin
      for (int i = 0; i < 7; i++) sr[i] <= '0;
      y_out <= '0;
    end else if (en) begin
      sr[0] <= x_in;
      for (int i = 1; i < 7; i++) sr[i] <= sr[i-1];
      y_out <= 16'(sum >>> 15);
    end
  end
endmodule
