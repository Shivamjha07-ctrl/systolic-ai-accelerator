RTL_ALL = rtl/systolic_pe.v rtl/postproc_quant.v rtl/systolic_array_4x4.v rtl/systolic_accel_top.v

.PHONY: all lint sim synth clean

all: lint sim synth

lint:
	verilator --lint-only -Wall --top-module systolic_accel_top $(RTL_ALL)

sim:
	python3 scripts/gemm_verify.py

synth:
	yosys -q -s synth/synth.ys

clean:
	rm -f *.vvp *.vcd synth/*.log
