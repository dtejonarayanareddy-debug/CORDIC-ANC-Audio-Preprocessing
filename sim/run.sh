#!/usr/bin/env bash
# =============================================================================
# sim/run.sh - run every testbench with Icarus Verilog (>= 11, tested with 12.0)
#   usage:  cd <repo root> && bash sim/run.sh
# =============================================================================
set -e
cd "$(dirname "$0")/.."
OUT=sim/build; mkdir -p "$OUT"
RTL="rtl/lfsr_noise.sv rtl/moving_avg_fir.sv rtl/fir_multiplier.sv rtl/snr_estimator.sv \
     rtl/precision_control.sv rtl/cordic_core.sv rtl/cordic_sincos.sv \
     rtl/anc_system_multiplier.sv rtl/anc_system_cordic.sv"
IV="iverilog -g2012"
filt() { grep -v "sorry: constant selects"; }

echo "== 1. moving-average FIR (impulse response, shift-add == multiplier) =="
$IV -s tb_moving_avg_fir -o $OUT/fir.vvp rtl/moving_avg_fir.sv rtl/fir_multiplier.sv tb/tb_moving_avg_fir.sv 2>&1 | filt || true
vvp $OUT/fir.vvp | grep -E "PASS|FAIL"

echo; echo "== 2. standalone CORDIC sin/cos accuracy vs iterations K =="
for K in 2 4 6 8 10 12 14 16; do
  TOL=0; [ $K -eq 16 ] && TOL=16
  $IV -s tb_cordic_sincos -P tb_cordic_sincos.K_ITER=$K -P tb_cordic_sincos.TOL_MAX_LSB=$TOL \
      -o $OUT/sc.vvp rtl/cordic_core.sv rtl/cordic_sincos.sv tb/tb_cordic_sincos.sv 2>&1 | filt || true
  vvp $OUT/sc.vvp | grep -E "CORDIC_SINCOS|PASS|FAIL"
done

run_anc() {   # $1 = NOISE_SHIFT  $2 = FIXED_K  $3 = SINE_AMP
  $IV -s tb_anc_compare -P tb_anc_compare.NOISE_SHIFT=$1 -P tb_anc_compare.FIXED_K=$2 \
      -P tb_anc_compare.SINE_AMP=$3 -o $OUT/anc.vvp $RTL tb/tb_anc_compare.sv 2>&1 | filt || true
  vvp $OUT/anc.vvp | grep -E "ANC_COMPARE|PASS|FAIL"
}

echo; echo "== 3. ANC, adaptive K, five input SNR levels =="
run_anc 0 0 2000     # ~ -1 dB   -> expect K=16
run_anc 0 0 8000     # ~ 11 dB   -> expect K=12
run_anc 1 0 8000     # ~ 17 dB   -> expect K=8
run_anc 2 0 8000     # ~ 23 dB   -> expect K=8
run_anc 3 0 8000     # ~ 29 dB   -> expect K=4

echo; echo "== 4. ANC accuracy vs fixed K (mic SNR ~ 11 dB) =="
for K in 2 3 4 6 8 10 12 16; do run_anc 0 $K 8000; done
