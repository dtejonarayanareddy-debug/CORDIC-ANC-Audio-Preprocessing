// =============================================================================
// cordic_sincos.sv - standalone CORDIC sine / cosine generator
//
//   cos_o = cos(angle), sin_o = sin(angle), Q1.15 (32768 = 1.0, saturated to
//   +-32767/-32768).  angle_i is a 16-bit binary angle: 65536 = 360 degrees.
//   The CORDIC gain is removed up front by loading x with 1/An(K) from a small
//   per-K table, so no multiplier is needed.
//   Latency: K + 1 clocks.  Accuracy improves with K (see sim/ results).
// =============================================================================
module cordic_sincos (
  input  logic               clk,
  input  logic               reset,
  input  logic               start,
  input  logic [4:0]         k_i,               // iterations 1..16
  input  logic        [15:0] angle_i,
  output logic               busy,
  output logic               done,
  output logic signed [15:0] sin_o,
  output logic signed [15:0] cos_o
);
  // 1/An(K) in Q1.15
  function automatic logic signed [15:0] inv_an(input logic [4:0] k);
    case (k)
      5'd1: inv_an = 16'd23170;
      5'd2: inv_an = 16'd20724;
      5'd3: inv_an = 16'd20106;
      5'd4: inv_an = 16'd19950;
      5'd5: inv_an = 16'd19911;
      5'd6: inv_an = 16'd19902;
      5'd7: inv_an = 16'd19899;
      5'd8: inv_an = 16'd19899;
      5'd9: inv_an = 16'd19899;
      5'd10: inv_an = 16'd19898;
      5'd11: inv_an = 16'd19898;
      5'd12: inv_an = 16'd19898;
      5'd13: inv_an = 16'd19898;
      5'd14: inv_an = 16'd19898;
      5'd15: inv_an = 16'd19898;
      5'd16: inv_an = 16'd19898;
      default: inv_an = 16'sd19898;
    endcase
  endfunction

  function automatic logic signed [15:0] sat16(input logic signed [17:0] v);
    if (v >  18'sd32767)       sat16 = 16'sd32767;
    else if (v < -18'sd32768)  sat16 = -16'sd32768;
    else                       sat16 = v[15:0];
  endfunction

  logic [4:0] k_c;
  always_comb k_c = (k_i == 5'd0) ? 5'd1 : ((k_i > 5'd16) ? 5'd16 : k_i);

  logic signed [17:0] xo, yo;

  cordic_core #(.W(16)) u_core (
    .clk(clk), .reset(reset), .start(start), .k_i(k_c),
    .x_i(inv_an(k_c)), .y_i(16'sd0), .angle_i({angle_i, 2'b00}),
    .busy(busy), .done(done), .x_o(xo), .y_o(yo)
  );

  assign cos_o = sat16(xo);
  assign sin_o = sat16(yo);
endmodule
