// =============================================================================
// anc_system_cordic.sv - CORDIC-based ANC with adaptive precision
//
//   Audio preprocessing pipeline (diagram):
//     mic --> MovingAvg8_FIR --> SNR_Estimator --> Precision_Control --> K
//   ANC datapath (same structure as the multiplier baseline):
//     noise_ref --> [CORDIC gain/phase adjust, K iterations] --> MovingAvg8_FIR
//               --> anti-noise ;   anc_out = mic_input - anti-noise
//
//   * No multiplier in the FIR or in the gain stage.  (SNR_Estimator uses two
//     squarers; it is a monitor, not part of the ANC datapath.)
//   * Gain stage: (noise_ref, 0) is rotated by theta(K) with theta chosen so
//     that An(K)*cos(theta) = 0.5, i.e. the CORDIC gain is absorbed into the
//     angle and x_out = 0.5 * noise_ref - the same 0.5 gain as the baseline.
//   * K comes from Precision_Control (or is fixed when FIXED_K != 0, used for
//     the accuracy-vs-K sweep).  Each sample needs K+1 clocks, so the sample
//     strobe must be at least K+2 clocks apart (cordic_overrun flags a miss).
//   * Reference for the SNR residual: the microphone signal delayed to the centre
//     of the 8-tap window (mean of x[n-3] and x[n-4]), so e = xf - ref is the
//     noise that the moving average removed.  The diagram calls this input
//     "N_ref"; this is one reading of it - see README.
// =============================================================================
module ANC_System_CORDIC #(
  parameter int WIN_LOG2 = 8,
  parameter int REF_TAP  = 3,                   // 0..5 (reference = mean of taps REF_TAP, REF_TAP+1)
  parameter int FIXED_K  = 0                    // 0 = adaptive, else forced K (1..16)
)(
  input  logic               clk,
  input  logic               reset,             // synchronous, active high
  input  logic               sample_en,
  input  logic signed [15:0] mic_input,
  input  logic signed [15:0] noise_ref,
  output logic signed [15:0] anc_out,
  output logic signed [15:0] filtered_o,        // xf[n] from the preprocessing FIR
  output logic signed [11:0] snr_db_q4_o,       // SNR meter (dB * 16)
  output logic [4:0]         k_o,               // iteration count in use
  output logic               cordic_overrun     // sticky: start requested while busy
);
  // angle for gain 0.5 (BAM18), per K
  function automatic logic [17:0] theta_gain(input logic [4:0] k);
    case (k)
      5'd1: theta_gain = 18'd50459;
      5'd2: theta_gain = 18'd52112;
      5'd3: theta_gain = 18'd52527;
      5'd4: theta_gain = 18'd52630;
      5'd5: theta_gain = 18'd52656;
      5'd6: theta_gain = 18'd52663;
      5'd7: theta_gain = 18'd52665;
      5'd8: theta_gain = 18'd52665;
      5'd9: theta_gain = 18'd52665;
      5'd10: theta_gain = 18'd52665;
      5'd11: theta_gain = 18'd52665;
      5'd12: theta_gain = 18'd52665;
      5'd13: theta_gain = 18'd52665;
      5'd14: theta_gain = 18'd52665;
      5'd15: theta_gain = 18'd52665;
      5'd16: theta_gain = 18'd52665;
      default: theta_gain = 18'd52665;
    endcase
  endfunction

  function automatic logic signed [15:0] sat16(input logic signed [17:0] v);
    if (v >  18'sd32767)       sat16 = 16'sd32767;
    else if (v < -18'sd32768)  sat16 = -16'sd32768;
    else                       sat16 = v[15:0];
  endfunction

  // ---------------- preprocessing pipeline ----------------
  logic signed [15:0] xf, ref_s;
  logic signed [15:0] mic_d [0:6];
  logic signed [11:0] snr_q4;
  logic               snr_vld;
  logic [39:0]        p_sig, p_noi;
  logic [4:0]         k_adapt;

  MovingAvg8_FIR u_pre_fir (
    .clk(clk), .reset(reset), .en(sample_en), .x_in(mic_input), .y_out(xf)
  );

  always_ff @(posedge clk) begin
    if (reset) for (int i = 0; i < 7; i++) mic_d[i] <= '0;
    else if (sample_en) begin
      mic_d[0] <= mic_input;
      for (int i = 1; i < 7; i++) mic_d[i] <= mic_d[i-1];
    end
  end
  // The 8-tap window is centred half-way between x[n-3] and x[n-4]; averaging the two
  // neighbouring taps (one adder + shift) aligns the reference with the centre.
  assign ref_s = 16'((17'(mic_d[REF_TAP]) + 17'(mic_d[REF_TAP+1])) >>> 1);

  SNR_Estimator #(.WIN_LOG2(WIN_LOG2)) u_snr (
    .clk(clk), .reset(reset), .en(sample_en), .xf_i(xf), .ref_i(ref_s),
    .snr_db_q4(snr_q4), .snr_valid(snr_vld), .p_signal_o(p_sig), .p_noise_o(p_noi)
  );

  Precision_Control u_prec (
    .clk(clk), .reset(reset), .snr_db_q4(snr_q4), .snr_valid(snr_vld), .k_o(k_adapt)
  );

  logic [4:0] k_use;
  assign k_use = (FIXED_K != 0) ? 5'(FIXED_K) : k_adapt;

  assign filtered_o  = xf;
  assign snr_db_q4_o = snr_q4;
  assign k_o         = k_use;

  // ---------------- CORDIC gain/phase adjust ----------------
  logic               c_busy, c_done;
  logic signed [17:0] c_x, c_y;
  logic signed [15:0] gain_adj_noise;

  cordic_core #(.W(16)) u_gain (
    .clk(clk), .reset(reset), .start(sample_en), .k_i(k_use),
    .x_i(noise_ref), .y_i(16'sd0), .angle_i(theta_gain(k_use)),
    .busy(c_busy), .done(c_done), .x_o(c_x), .y_o(c_y)
  );

  always_ff @(posedge clk) begin
    if (reset)       gain_adj_noise <= '0;
    else if (c_done) gain_adj_noise <= sat16(c_x);
  end

  always_ff @(posedge clk) begin
    if (reset)                      cordic_overrun <= 1'b0;
    else if (sample_en && c_busy)   cordic_overrun <= 1'b1;
  end

  // ---------------- anti-noise FIR (shift-add) and subtraction ----------------
  logic signed [15:0] filtered_anti_noise;

  MovingAvg8_FIR u_noise_fir (
    .clk(clk), .reset(reset), .en(sample_en),
    .x_in(gain_adj_noise), .y_out(filtered_anti_noise)
  );

  logic signed [16:0] diff;
  assign diff    = 17'(mic_input) - 17'(filtered_anti_noise);
  assign anc_out = (diff >  17'sd32767)  ? 16'sd32767 :
                   (diff < -17'sd32768)  ? -16'sd32768 : diff[15:0];
endmodule
