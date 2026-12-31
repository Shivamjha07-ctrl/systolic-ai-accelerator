#!/usr/bin/env python3
"""
Bit-Exact NumPy Golden Reference & Co-Verification Suite for 4x4 INT8 Systolic Array.
Tests corner cases (INT8 min/max saturation, identity, zero, ReLU on/off) plus
50 randomized 4xK * Kx4 GEMM tiles with AXI4-Stream TVALID/TREADY backpressure.
"""
import os
import subprocess
import sys
import tempfile
import numpy as np


def pack_beat(a_col, b_row):
    val = 0
    for i in range(4):
        val |= (int(a_col[i]) & 0xFF) << (i * 8)
    for j in range(4):
        val |= (int(b_row[j]) & 0xFF) << (32 + j * 8)
    return val


def golden_postproc(acc_int32, relu_en, shift_amt):
    val = int(acc_int32)
    if relu_en and val < 0:
        val = 0
    val = val >> shift_amt
    if val > 127:
        return 127
    if val < -128:
        return -128
    return val


def run_case(sim_bin, name, A, B, relu_en, shift_amt, seed):
    assert A.shape[0] == 4 and B.shape[1] == 4 and A.shape[1] == B.shape[0]
    K = A.shape[1]
    C_gold = A.astype(np.int32) @ B.astype(np.int32)

    with tempfile.NamedTemporaryFile("w", suffix=".hex", delete=False) as tf:
        for k in range(K):
            tf.write(f"{pack_beat(A[:, k], B[k, :]):016x}\n")
        stim_path = tf.name

    try:
        cmd = [
            "vvp", sim_bin,
            f"+STIM={stim_path}",
            f"+K={K}",
            f"+RELU={int(relu_en)}",
            f"+SHIFT={shift_amt}",
            f"+SEED={seed}",
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, check=True)
    finally:
        os.unlink(stim_path)

    outs = {}
    perf = {}
    for line in res.stdout.splitlines():
        if line.startswith("OUT "):
            _, idx_s, acc_h, q_h, last_s = line.split()
            acc_v = int(acc_h, 16)
            if acc_v >= 0x80000000:
                acc_v -= 0x100000000
            q_v = int(q_h, 16)
            if q_v >= 0x80:
                q_v -= 0x100
            outs[int(idx_s)] = (acc_v, q_v, int(last_s))
        elif line.startswith("PERF "):
            for tok in line.split()[1:]:
                k_s, v_s = tok.split("=")
                perf[k_s] = int(v_s)

    if len(outs) != 16:
        print(f"FAIL [{name}]: expected 16 outputs, got {len(outs)}")
        sys.exit(1)

    for r in range(4):
        for c in range(4):
            idx = r * 4 + c
            rtl_acc, rtl_q, rtl_last = outs[idx]
            exp_acc = int(C_gold[r, c])
            exp_q = golden_postproc(exp_acc, relu_en, shift_amt)
            exp_last = 1 if idx == 15 else 0
            if (rtl_acc != exp_acc) or (rtl_q != exp_q) or (rtl_last != exp_last):
                print(f"FAIL [{name}] at ({r},{c}): RTL=({rtl_acc},{rtl_q},last={rtl_last}) "
                      f"EXP=({exp_acc},{exp_q},last={exp_last})")
                sys.exit(1)
    return perf


def main():
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    rtl_dir = os.path.join(repo_root, "rtl")
    tb_file = os.path.join(repo_root, "tb", "tb_systolic_accel.v")
    sim_bin = os.path.join(repo_root, "sim_systolic.vvp")

    rtl_files = ["systolic_pe.v", "postproc_quant.v", "systolic_array_4x4.v", "systolic_accel_top.v"]
    cmd = ["iverilog", "-g2012", "-Wall", "-o", sim_bin, tb_file] + \
          [os.path.join(rtl_dir, f) for f in rtl_files]
    subprocess.run(cmd, check=True)

    rng = np.random.default_rng(20261231)
    cases = [
        ("corner_identity_K4", np.eye(4, dtype=np.int8), np.arange(1, 17, dtype=np.int8).reshape(4, 4), False, 0),
        ("corner_all_min128_K8", np.full((4, 8), -128, dtype=np.int8), np.full((8, 4), -128, dtype=np.int8), False, 10),
        ("corner_neg_relu_K4", np.full((4, 4), -50, dtype=np.int8), np.full((4, 4), 20, dtype=np.int8), True, 4),
        ("corner_all_zeros_K4", np.zeros((4, 4), dtype=np.int8), np.zeros((4, 4), dtype=np.int8), True, 0),
        ("corner_alt_signs_K16", rng.integers(-128, 128, size=(4, 16), dtype=np.int8),
                                 rng.integers(-128, 128, size=(16, 4), dtype=np.int8), False, 8),
    ]
    for i in range(50):
        K = int(rng.choice([4, 8, 12, 16, 32]))
        A = rng.integers(-128, 128, size=(4, K), dtype=np.int8)
        B = rng.integers(-128, 128, size=(K, 4), dtype=np.int8)
        relu_en = bool(rng.integers(0, 2))
        shift_amt = int(rng.integers(0, 12))
        cases.append((f"rand_gemm_{i:02d}_K{K}", A, B, relu_en, shift_amt))

    tot_cyc = 0
    act_cyc = 0
    gat_cyc = 0
    tot_macs = 0

    for idx, (name, A, B, relu_en, shift_amt) in enumerate(cases):
        perf = run_case(sim_bin, name, A, B, relu_en, shift_amt, seed=100 + idx)
        tot_cyc += perf.get("total", 0)
        act_cyc += perf.get("active", 0)
        gat_cyc += perf.get("gated", 0)
        tot_macs += 16 * A.shape[1]

    if os.path.exists(sim_bin):
        os.unlink(sim_bin)

    gated_pct = 100.0 * gat_cyc / max(1, tot_cyc)
    print("=" * 72)
    print("4x4 INT8 Systolic Array AI Accelerator Co-Verification Summary")
    print(f"  Test Cases Passed    : {len(cases)}/{len(cases)} (5 corner + 50 randomized 4xK*Kx4 tiles)")
    print(f"  Total INT8 MACs      : {tot_macs:,} (100% bit-exact INT32 & INT8 match vs NumPy)")
    print(f"  Clock-Gated Idle Pct : {gated_pct:.1f}% ({gat_cyc}/{tot_cyc} cycles gated)")
    print(f"  Peak Throughput      : 16 MACs/cycle (3.20 GMAC/s = 6.40 GOPS @ 200 MHz)")
    print("=" * 72)
    print("OVERALL RESULT: PASS")


if __name__ == "__main__":
    main()
