// =============================================================================
// precision_control.sv - adaptive iteration control (diagram block 3)
//
//   SNR_est range (dB)    K (CORDIC iterations)
//   < 5                   16   high precision
//   5  .. < 15            12   medium precision
//   15 .. < 25             8   low precision
//   >= 25                  4   minimum precision
//
//   High SNR -> lower K -> lower latency / power;  low SNR -> higher K.
//   K is updated only when a new SNR estimate arrives (snr_valid) and resets
//   to the highest precision until the first estimate is available.
//   Thresholds are in Q8.4 dB (5 dB = 80, 15 dB = 240, 25 dB = 400).
// =============================================================================
module Precision_Control #(
  parameter logic signed [11:0] TH_LOW  = 12'sd80,
  parameter logic signed [11:0] TH_MID  = 12'sd240,
  parameter logic signed [11:0] TH_HIGH = 12'sd400,
  parameter logic [4:0] K_HIGH_PREC = 5'd16,
  parameter logic [4:0] K_MEDIUM    = 5'd12,
  parameter logic [4:0] K_LOW_PREC  = 5'd8,
  parameter logic [4:0] K_MINIMUM   = 5'd4
)(
  input  logic               clk,
  input  logic               reset,             // synchronous, active high
  input  logic signed [11:0] snr_db_q4,
  input  logic               snr_valid,
  output logic [4:0]         k_o
);
  always_ff @(posedge clk) begin
    if (reset) k_o <= K_HIGH_PREC;
    else if (snr_valid) begin
      if      (snr_db_q4 < TH_LOW)  k_o <= K_HIGH_PREC;
      else if (snr_db_q4 < TH_MID)  k_o <= K_MEDIUM;
      else if (snr_db_q4 < TH_HIGH) k_o <= K_LOW_PREC;
      else                          k_o <= K_MINIMUM;
    end
  end
endmodule
