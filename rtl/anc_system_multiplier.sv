// =============================================================================
// anc_system_multiplier.sv - Standard multiplier-based ANC (BASELINE)
//
//   noise_ref --> [gain 0.5 via `*`] --> FIR_Multiplier --> anti-noise
//   anc_out = mic_input - anti-noise
//
// Differences from the first version of this file (bug fixes):
//   1. The LFSR value is now SIGNED.  Before, it was an unsigned wire, which
//      made the whole expression unsigned: (lfsr * 16'sd16384) >>> 15 was
//      evaluated in 16 bits, overflowed, and the gain stage returned 0 for
//      every input (verified in simulation).  Now the product is a 32-bit
//      signed value, so 0.5 * x is exact.
//   2. Noise is an explicit input (noise_ref) shared with the CORDIC system
//      instead of an LFSR hidden inside each design, so both see identical data.
//   3. All state advances on `sample_en` (one audio sample per strobe).  The
//      CORDIC version needs up to K+1 clocks per sample; using the same strobe
//      keeps both systems on the same sample timing.
// =============================================================================
module ANC_System_Multiplier (
  input  logic               clk,
  input  logic               reset,             // synchronous, active high
  input  logic               sample_en,
  input  logic signed [15:0] mic_input,
  input  logic signed [15:0] noise_ref,
  output logic signed [15:0] anc_out
);
  logic signed [15:0] gain_adj_noise;
  logic signed [15:0] filtered_anti_noise;
  logic signed [31:0] prod;

  assign prod = noise_ref * 16'sd16384;          // Q1.15 gain 0.5 -> infers a multiplier

  always_ff @(posedge clk) begin
    if (reset)          gain_adj_noise <= '0;
    else if (sample_en) gain_adj_noise <= 16'(prod >>> 15);
  end

  FIR_Multiplier noise_filter (
    .clk(clk), .reset(reset), .en(sample_en),
    .x_in(gain_adj_noise), .y_out(filtered_anti_noise)
  );

  logic signed [16:0] diff;
  assign diff    = 17'(mic_input) - 17'(filtered_anti_noise);
  assign anc_out = (diff >  17'sd32767)  ? 16'sd32767 :
                   (diff < -17'sd32768)  ? -16'sd32768 : diff[15:0];
endmodule
