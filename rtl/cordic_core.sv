// =============================================================================
// cordic_core.sv - iterative CORDIC, circular ROTATION mode, adaptive K
//
//   Rotates the vector (x_i, y_i) by angle_i using shift-and-add only.
//   One micro-rotation per clock, K iterations per operation (K = k_i,
//   clamped to 1..16), so latency = K + 1 clocks from `start` to `done`.
//   (This replaces the earlier fully-unrolled combinational version: one
//   small datapath is reused for every iteration.)
//
//   angle_i : 18-bit binary angle, 2*pi = 2^18.  The top two bits select the
//             quadrant (vector is pre-rotated by 0/90/180/270 deg); the
//             remaining 16 bits (0..90 deg) go through the CORDIC.
//   x_o,y_o : raw result, W+2 bits (2 guard bits), still carrying the CORDIC
//             gain An(K) = prod sqrt(1 + 2^-2i)  (1.414 for K=1 .. 1.6468).
//             Wrappers compensate (see cordic_sincos.sv, anc_system_cordic.sv).
//
//   Handshake: pulse `start` while !busy (it is ignored while busy);
//              `done` pulses 1 clock when x_o/y_o are valid (they then hold).
// =============================================================================
module cordic_core #(
  parameter int W = 16
)(
  input  logic                clk,
  input  logic                reset,            // synchronous, active high
  input  logic                start,
  input  logic [4:0]          k_i,              // iterations, clamped to 1..16
  input  logic signed [W-1:0] x_i,
  input  logic signed [W-1:0] y_i,
  input  logic        [17:0]  angle_i,
  output logic                busy,
  output logic                done,
  output logic signed [W+1:0] x_o,
  output logic signed [W+1:0] y_o
);
  localparam int DW = W + 2;

  // atan(2^-i) in the same 18-bit binary-angle format
  function automatic logic signed [17:0] atan_lut(input logic [4:0] i);
    case (i)
      5'd0: atan_lut = 18'd32768;
      5'd1: atan_lut = 18'd19344;
      5'd2: atan_lut = 18'd10221;
      5'd3: atan_lut = 18'd5188;
      5'd4: atan_lut = 18'd2604;
      5'd5: atan_lut = 18'd1303;
      5'd6: atan_lut = 18'd652;
      5'd7: atan_lut = 18'd326;
      5'd8: atan_lut = 18'd163;
      5'd9: atan_lut = 18'd81;
      5'd10: atan_lut = 18'd41;
      5'd11: atan_lut = 18'd20;
      5'd12: atan_lut = 18'd10;
      5'd13: atan_lut = 18'd5;
      5'd14: atan_lut = 18'd3;
      5'd15: atan_lut = 18'd1;
      default: atan_lut = 18'd0;
    endcase
  endfunction

  logic signed [DW-1:0] x_r, y_r;
  logic signed [17:0]   z_r;
  logic [4:0]           iter, k_lat, k_c;

  always_comb k_c = (k_i == 5'd0) ? 5'd1 : ((k_i > 5'd16) ? 5'd16 : k_i);

  // quadrant pre-rotation of the input vector
  logic signed [DW-1:0] xe, ye, xs, ys;
  always_comb begin
    xe = DW'(x_i);
    ye = DW'(y_i);
    case (angle_i[17:16])
      2'd0:    begin xs =  xe; ys =  ye; end
      2'd1:    begin xs = -ye; ys =  xe; end
      2'd2:    begin xs = -xe; ys = -ye; end
      default: begin xs =  ye; ys = -xe; end
    endcase
  end

  // one micro-rotation
  logic signed [DW-1:0] x_sh, y_sh;
  logic signed [17:0]   a_i;
  always_comb begin
    x_sh = x_r >>> iter;
    y_sh = y_r >>> iter;
    a_i  = atan_lut(iter);
  end

  always_ff @(posedge clk) begin
    if (reset) begin
      busy <= 1'b0; done <= 1'b0; iter <= '0; k_lat <= '0;
      x_r <= '0; y_r <= '0; z_r <= '0;
    end else begin
      done <= 1'b0;
      if (!busy) begin
        if (start) begin
          x_r   <= xs;
          y_r   <= ys;
          z_r   <= {2'b00, angle_i[15:0]};
          iter  <= '0;
          k_lat <= k_c;
          busy  <= 1'b1;
        end
      end else begin
        if (!z_r[17]) begin                      // z >= 0 : rotate +
          x_r <= x_r - y_sh;
          y_r <= y_r + x_sh;
          z_r <= z_r - a_i;
        end else begin                           // z <  0 : rotate -
          x_r <= x_r + y_sh;
          y_r <= y_r - x_sh;
          z_r <= z_r + a_i;
        end
        if (iter == k_lat - 5'd1) begin
          busy <= 1'b0;
          done <= 1'b1;
        end else begin
          iter <= iter + 5'd1;
        end
      end
    end
  end

  assign x_o = x_r;
  assign y_o = y_r;
endmodule
