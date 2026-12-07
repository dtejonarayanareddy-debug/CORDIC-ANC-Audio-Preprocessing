// =============================================================================
// lfsr_noise.sv - 16-bit Fibonacci LFSR white-noise source
//   Polynomial x^16 + x^14 + x^13 + x^11 + 1 (maximal length, period 65535)
//   Output is the register interpreted as SIGNED 16-bit (zero-mean noise).
//   The same module feeds both ANC systems so the comparison is fair.
// =============================================================================
module LFSR_Noise #(
  parameter logic [15:0] SEED = 16'hACE1       // must be non-zero
)(
  input  logic               clk,
  input  logic               reset,            // synchronous, active high
  input  logic               en,               // advance one step (sample strobe)
  output logic signed [15:0] noise_out
);
  logic [15:0] state;
  wire         fb = state[15] ^ state[13] ^ state[12] ^ state[10];

  always_ff @(posedge clk) begin
    if (reset)   state <= SEED;
    else if (en) state <= {state[14:0], fb};
  end

  assign noise_out = $signed(state);
endmodule
