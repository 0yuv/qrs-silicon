IVERILOG ?= iverilog
VERILATOR ?= verilator
PY ?= python3

RTL := rtl/qrs_detector.v
TB  := tests/tb_qrs.cpp
OBJ := build/obj_qrs

.PHONY: lint sim samples synth gds test

# Static lint of the RTL.
lint:
	$(VERILATOR) --lint-only -Wall -Wno-DECLFILENAME $(RTL) --top-module qrs_detector

# Export a MIT-BIH record to integer samples for the testbench.
samples:
	$(PY) scripts/export_for_tb.py 100 20000 build/rec100.txt

# Build and run the Verilator co-simulation.
sim: $(OBJ)/Vqrs_detector
	./build/tb_qrs build/rec100.txt > build/rtl_peaks.txt
	@echo "detections: $$(wc -l < build/rtl_peaks.txt)"

$(OBJ)/Vqrs_detector: $(RTL) $(TB)
	@mkdir -p build
	$(VERILATOR) --cc --exe --build -Wno-fatal $(RTL) $(TB) -o ../tb_qrs --Mdir $(OBJ)

# RTL vs golden-model comparison.
test: sim
	$(PY) scripts/compare.py

# Synthesis with Yosys: report area in cells and estimated fmax.
synth:
	yosys -p "read_verilog $(RTL); synth -top qrs_detector; stat" 2>&1 | grep -A20 "Chip area\|Number of cells\|=== qrs_detector ==="

# Full RTL -> sky130 GDS-II flow in the OSIC container (OpenROAD + Yosys + KLayout).
# Produces gds/qrs_detector.gds, the routed netlist, and an STA sweep.
gds:
	bash scripts/run_gds.sh
