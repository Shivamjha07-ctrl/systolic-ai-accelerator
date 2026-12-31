# 4x4 INT8 Systolic Array AI Matrix-Multiply Accelerator

[![CI](https://img.shields.io/badge/CI-Verilator%20%7C%20Icarus%20%7C%20Yosys-brightgreen)](.github/workflows/ci.yml)
[![Throughput](https://img.shields.io/badge/Peak-16%20MACs%2Fcycle%20(6.4%20GOPS%20%40%20200MHz)-blue)](#verification--synthesis-results)
[![Verification](https://img.shields.io/badge/NumPy%20Co--Sim-55%2F55%20Bit--Exact-success)](#verification--synthesis-results)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A synthesizable **4x4 Output-Stationary INT8xINT8 -> INT32 Systolic Array GEMM Accelerator** featuring integrated diagonal input skew buffers, an **AXI4-Stream (`TVALID`/`TREADY`/`TLAST`) streaming dataflow interface**, a fused **ReLU + arithmetic-shift INT8 requantization pipeline**, and **activity-based clock-enable gating** for low-power edge AI inference.

## Dataflow Architecture

```mermaid
flowchart LR
    IN["AXI4-Stream Input<br/>64-bit: A_col[31:0] + B_row[63:32]<br/>(Arbitrary K Dimension)"] --> SKEW["Diagonal Input<br/>Skew Shift-Registers"]
    SKEW --> ARR["4x4 Output-Stationary<br/>Systolic Array<br/>(16x INT8->INT32 PEs)"]
    ARR --> PP["Post-Processing Unit<br/>ReLU + Right-Shift +<br/>INT8 Clamping [-128, 127]"]
    PP --> OUT["AXI4-Stream Output<br/>16 Beats Row-Major<br/>(INT32 + INT8 Quantized)"]
    CTRL["FSM + Activity<br/>Clock-Gating Control"] -. "pe_clk_active" .-> ARR
```

## Key Engineering Highlights
- **Output-Stationary 4x4 PE Mesh**: 16 pipelined INT8xINT8 -> INT32 MAC Processing Elements delivering **16 MACs/cycle** (3.20 GMAC/s = **6.40 GOPS @ 200 MHz**) with zero external input-skewing burden thanks to integrated diagonal skew shift-registers.
- **Arbitrary Inner Dimension (`4xK * Kx4`)**: Streams `K` packed 64-bit AXI4-Stream beats terminated by `s_axis_tlast`, automatically draining `2N - 2 = 6` cycles before streaming 16 row-major results under full `m_axis_tready` backpressure.
- **Fused Neural Post-Processing**: Hardware ReLU activation, configurable arithmetic right-shift scaling (`cfg_shift_amt[4:0]`), and symmetric signed INT8 saturation clamping (`[-128, 127]`).
- **Low-Power Activity Gating**: Disables PE array datapath toggles whenever idle or streaming output, gating **62.0% of total simulation cycles** with real-time cycle telemetry (`perf_active_cycles`, `perf_gated_cycles`).

## Verification & Synthesis Results

| Metric | Verified Result | Tool / Method |
|---|---|---|
| Static Lint (`verilator --lint-only -Wall`) | **0 warnings, 0 errors** | Verilator 5.006 |
| Bit-Exact NumPy Co-Verification | **55 / 55 tiles PASS** (11,136 INT8 MACs) | Icarus Verilog 11.0 + NumPy |
| Corner Cases Tested | `-128 x -128` overflow, ReLU clamp, zeros, identity, `K=4..32` | `scripts/gemm_verify.py` |
| Activity Clock-Gating Idle Ratio | **62.0%** (1,676 / 2,702 cycles gated) | Hardware Power Counters |
| Logic Synthesis (`systolic_accel_top`) | **14,685 cells**, **1,003 FFs**, **0 latches** | Yosys 0.23 (`check -assert`) |

## Quickstart
```bash
make lint    # Run Verilator -Wall strict lint
make sim     # Run 55-tile bit-exact NumPy vs RTL co-verification
make synth   # Run Yosys synthesis & latch-free verification
make all     # Full lint + co-sim + synthesis pipeline
```
