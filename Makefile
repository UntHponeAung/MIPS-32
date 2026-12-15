# Run from the repository root. Verilator's Python package uses the -cli name.
VERILATOR ?= $(shell command -v verilator || command -v verilator-cli || echo verilator)
SOURCES := $(wildcard rtl/*.sv) sim/tb.sv
OPTIONS := --timing --timescale 1ns/1ps --top-module tb

.PHONY: test sum fib lint clean

test: build/Vtb
	./build/Vtb

sum: build/Vtb
	./build/Vtb +sum +trace

fib: build/Vtb
	./build/Vtb +fib +trace

lint:
	$(VERILATOR) --lint-only -Wall $(OPTIONS) $(SOURCES)

# Changes to a .hex file need no rebuild. The testbench reads it at run time.
build/Vtb: $(SOURCES) Makefile
	$(VERILATOR) --binary --trace -j 2 --Mdir build $(OPTIONS) $(SOURCES)

clean:
	rm -rf build cpu.vcd
