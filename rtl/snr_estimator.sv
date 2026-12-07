// =============================================================================
// snr_estimator.sv - real-time SNR estimation (diagram block 2)
//
//   e[n]      = xf[n] - ref[n]                (residual, "Noise Floor" reference)
//   P_signal  = (sum over window of xf[n]^2) >> L      (accumulate, scale)
//   P_noise   = (sum over window of e[n]^2 ) >> L
//   SNR_est   = 10*log10( P_signal / (P_noise + eps) )     [dB]
//
//   Hardware-friendly log: 10*log10(x) = 3.0103 * log2(x)
//     * log2 via leading-one detector + 4 mantissa bits (Mitchell, error
//       <= 0.086 in log2  ->  about +-0.26 dB)
//     * x3.0103 implemented as  d*3 + (d>>>7)  (3.0078, 0.08 % error)
//   No divider and no log table.  The two squarers use `*`; they are the only
//   multipliers in the preprocessing pipeline.
//
//   Output snr_db_q4 is signed Q8.4 (value in dB = snr_db_q4 / 16).
//   One new estimate per window of 2^WIN_LOG2 samples; snr_valid pulses 1 clk.
// =============================================================================
module SNR_Estimator #(
  parameter int WIN_LOG2 = 8,                   // window = 256 samples
  parameter int L        = WIN_LOG2             // scaling shift (>> L = mean power)
)(
  input  logic                clk,
  input  logic                reset,            // synchronous, active high
  input  logic                en,               // sample strobe
  input  logic signed [15:0]  xf_i,             // filtered signal
  input  logic signed [15:0]  ref_i,            // reference the residual is taken against
  output logic signed [11:0]  snr_db_q4,
  output logic                snr_valid,
  output logic [39:0]         p_signal_o,
  output logic [39:0]         p_noise_o
);
  localparam int AW  = 32 + WIN_LOG2;
  localparam int WIN = 1 << WIN_LOG2;

  logic signed [16:0] e;
  logic        [31:0] sq_s, sq_n;
  logic signed [33:0] t_s, t_n;
  assign e    = 17'(xf_i) - 17'(ref_i);
  assign t_s  = xf_i * xf_i;                    // xf^2   (< 2^30)
  assign t_n  = e * e;                          // e^2    (< 2^32)
  assign sq_s = t_s[31:0];
  assign sq_n = t_n[31:0];

  logic [AW-1:0]       acc_s, acc_n;
  logic [WIN_LOG2-1:0] cnt;
  logic                calc;
  logic [39:0]         p_s, p_n;

  // log2 in Q4: {integer part (6 b), 4 fractional bits}
  function automatic logic [9:0] log2_q4(input logic [39:0] v);
    int          pos;
    logic [39:0] t;
    pos = 0;
    for (int b = 0; b < 40; b++) if (v[b]) pos = b;
    t = v << (39 - pos);                        // leading one now at bit 39
    return {pos[5:0], t[38:35]};
  endfunction

  logic [39:0]        ps1, pn1;
  logic signed [10:0] diff;
  logic signed [11:0] db;

  always_comb begin
    ps1  = (p_s == 0) ? 40'd1 : p_s;            // avoid log2(0)
    pn1  = p_n + 40'd1;                         // + epsilon
    diff = $signed({1'b0, log2_q4(ps1)}) - $signed({1'b0, log2_q4(pn1)});
    db   = 12'(diff * 3) + 12'(diff >>> 7);     // x 3.0103
  end

  always_ff @(posedge clk) begin
    if (reset) begin
      acc_s <= '0; acc_n <= '0; cnt <= '0; calc <= 1'b0;
      p_s <= '0; p_n <= '0; snr_db_q4 <= '0; snr_valid <= 1'b0;
    end else begin
      snr_valid <= 1'b0;
      calc      <= 1'b0;
      if (en) begin
        if (cnt == WIN_LOG2'(WIN - 1)) begin
          p_s   <= 40'((acc_s + AW'(sq_s)) >> L);
          p_n   <= 40'((acc_n + AW'(sq_n)) >> L);
          acc_s <= '0; acc_n <= '0; cnt <= '0;
          calc  <= 1'b1;
        end else begin
          acc_s <= acc_s + AW'(sq_s);
          acc_n <= acc_n + AW'(sq_n);
          cnt   <= cnt + 1'b1;
        end
      end
      if (calc) begin
        snr_db_q4 <= db;
        snr_valid <= 1'b1;
      end
    end
  end

  assign p_signal_o = p_s;
  assign p_noise_o  = p_n;
endmodule
