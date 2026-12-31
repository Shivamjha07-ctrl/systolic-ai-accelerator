# 4x4 INT8 Systolic AI Accelerator Specification

## Streaming Protocol
- **Input (`s_axis_tdata[63:0]`)**: Each beat supplies column `k` of `A` (`[7:0]=A[0,k]`, `[15:8]=A[1,k]`, `[23:16]=A[2,k]`, `[31:24]=A[3,k]`) and row `k` of `B` (`[39:32]=B[k,0]`, ..., `[63:56]=B[k,3]`). Assert `s_axis_tlast` on beat `K-1`.
- **Drain Phase**: After the final beat, the FSM automatically injects zero inputs for `2N - 2 = 6` cycles so the final wavefront reaches `PE[3][3]`.
- **Output (`m_axis_tdata[31:0]`, `m_axis_qdata[7:0]`)**: Emits 16 row-major outputs (`C[0,0]` through `C[3,3]`) with simultaneous full-precision INT32 and ReLU+requantized INT8 outputs.
