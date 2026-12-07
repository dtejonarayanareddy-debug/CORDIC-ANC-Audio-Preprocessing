`timescale 1ns / 1ps
// =============================================================================
// tb_anc_compare.sv - multiplier baseline vs CORDIC ANC, identical stimulus
//
// Scenario (feed-forward ANC with a known acoustic path):
//   clean[n] = SINE_AMP * sin(0.1 n)                 wanted signal
//   N[n]     = LFSR noise >>> NOISE_SHIFT            reference noise
//   path[n]  = ( sum_{k=1..8} (N[n-k] >>> 1) ) >>> 3   noise as heard at the mic
//   mic[n]   = clean[n] + path[n]
// Both systems regenerate the anti-noise from N with the same nominal model
// (gain 0.5, 8-tap moving average, one-sample pipeline delay), so a perfect
// implementation returns anc_out[n] == clean[n].  What is left over,
// anc_out - clean, is the arithmetic error of each implementation:
//   * multiplier baseline : must be exactly 0 (integer arithmetic is exact)
//   * CORDIC system       : depends on the iteration count K
//
// One sample every PERIOD clocks (must be >= K+2 for the iterative CORDIC).
// Parameters: NOISE_SHIFT (0..4 -> mic SNR ~4.6 .. 28.6 dB), FIXED_K (0 = adaptive).
// =============================================================================
module tb_anc_compare;
  parameter int NOISE_SHIFT = 0;
  parameter int FIXED_K     = 0;
  parameter int NSAMP       = 4096;
  parameter int PERIOD      = 20;               // clocks per audio sample
  parameter int SINE_AMP    = 8000;
  parameter int SETTLE      = 512;              // ignore first 512 samples (K still at reset value)

  logic clk = 0, reset = 1, sample_en = 0;
  logic signed [15:0] mic, noise;
  wire  signed [15:0] lfsr_out;
  wire  signed [15:0] out_m, out_c, xf_c;
  wire  signed [11:0] snr_q4;
  wire  [4:0]         k_c;
  wire                ovr;

  always #5 clk = ~clk;                          // 100 MHz

  LFSR_Noise u_lfsr (.clk(clk), .reset(reset), .en(sample_en), .noise_out(lfsr_out));
  assign noise = lfsr_out >>> NOISE_SHIFT;

  ANC_System_Multiplier u_base (
    .clk(clk), .reset(reset), .sample_en(sample_en),
    .mic_input(mic), .noise_ref(noise), .anc_out(out_m));

  ANC_System_CORDIC #(.FIXED_K(FIXED_K)) u_cordic (
    .clk(clk), .reset(reset), .sample_en(sample_en),
    .mic_input(mic), .noise_ref(noise), .anc_out(out_c),
    .filtered_o(xf_c), .snr_db_q4_o(snr_q4), .k_o(k_c), .cordic_overrun(ovr));

  // ---- bookkeeping ----
  integer n, k, clean_i, path_i, hsum, nzero_m, ncnt;
  integer hist [0:7];
  integer last_k;
  real    p_clean, p_path, p_res_c, p_res_c_all, res_c_i, max_res_c, max_res_m;
  real    snr_true, nr_db, snr_est_db;
  integer k_hist [0:16];

  initial begin
    for (k = 0; k < 8;  k++) hist[k] = 0;
    for (k = 0; k < 17; k++) k_hist[k] = 0;
    p_clean = 0; p_path = 0; p_res_c = 0; max_res_c = 0; max_res_m = 0; nzero_m = 0; ncnt = 0;
    last_k = -1;
    mic = 0;
    repeat (4) @(negedge clk);
    reset = 0;
    repeat (2) @(negedge clk);

    for (n = 0; n < NSAMP; n = n + 1) begin
      clean_i = $rtoi($floor(SINE_AMP * $sin(0.1 * n) + 0.5));
      hsum = 0;
      for (k = 0; k < 8; k++) hsum = hsum + hist[k];
      path_i = hsum >>> 3;                        // same floor behaviour as the RTL
      mic = clean_i + path_i;

      // shift reference-path history with this sample's gain output (N >>> 1)
      for (k = 7; k > 0; k--) hist[k] = hist[k-1];
      hist[0] = noise >>> 1;

      @(negedge clk); sample_en = 1;
      @(negedge clk); sample_en = 0;
      repeat (PERIOD - 2) @(negedge clk);

      // outputs settled: compare against the clean signal
      res_c_i = out_c - clean_i;
      if (n >= SETTLE) begin
        if (out_m !== clean_i[15:0]) nzero_m = nzero_m + 1;
        if ((out_m - clean_i) > max_res_m || (clean_i - out_m) > max_res_m)
          max_res_m = (out_m > clean_i) ? out_m - clean_i : clean_i - out_m;
        p_clean = p_clean + 1.0 * clean_i * clean_i;
        p_path  = p_path  + 1.0 * path_i  * path_i;
        p_res_c = p_res_c + res_c_i * res_c_i;
        if ((res_c_i < 0 ? -res_c_i : res_c_i) > max_res_c) max_res_c = (res_c_i < 0 ? -res_c_i : res_c_i);
        ncnt = ncnt + 1;
      end
      if (k_c <= 16) k_hist[k_c] = k_hist[k_c] + 1;
      if ($test$plusargs("verbose") && k_c != last_k) begin
        $display("  n=%0d  SNR_est=%0.2f dB  K=%0d", n, snr_q4/16.0, k_c);
        last_k = k_c;
      end
    end

    snr_true   = 10.0 * $log10(p_clean / p_path);
    snr_est_db = snr_q4 / 16.0;
    nr_db      = (p_res_c > 0.0) ? 10.0 * $log10(p_path / p_res_c) : 99.9;

    $display("ANC_COMPARE NOISE_SHIFT=%0d FIXED_K=%0d | mic SNR true=%0.1f dB est=%0.1f dB | final K=%0d | baseline mismatches=%0d (max |err|=%0.0f) | CORDIC residual rms=%0.2f LSB max=%0.0f LSB | noise reduction=%0.1f dB | overrun=%0d",
             NOISE_SHIFT, FIXED_K, snr_true, snr_est_db, k_c, nzero_m, max_res_m,
             $sqrt(p_res_c / ncnt), max_res_c, nr_db, ovr);

    if (nzero_m == 0 && !ovr) $display("PASS: baseline bit-exact, no CORDIC overrun");
    else                      $display("FAIL: baseline mismatches=%0d overrun=%0d", nzero_m, ovr);
    $finish;
  end
endmodule
