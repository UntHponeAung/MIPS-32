# 32-bit Single-Cycle MIPS Processor

As part of my second year at the University of Southampton, I designed a control unit, a register file and an arithmetic logic unit (ALU) in SystemVerilog. These were three separate modules for my ELEC2322 coursework. I wanted to take this further and see how the three modules would work together to actually execute a program.

The aim of this project was to integrate them into a 32-bit single-cycle processor. I kept the instruction set small so I could follow what happens to each instruction from the point it's fetched to the point the result is stored.

## How the processor works

In a single-cycle processor, everything required for one instruction has to happen within one clock cycle. For example, in the case of a load word instruction, the processor has to fetch the instruction, read the base register, calculate the address, read the data memory and write the value back into a register.

I used separate instruction and data memories as both need to be accessed within the same cycle. Each memory holds 64 words. The register file has 32 registers, each 32 bits wide, with two read ports and one write port.

| Instruction | What the processor uses it for |
|---|---|
| `add`, `sub` | Adding or subtracting two register values |
| `and`, `or` | Performing bitwise operations on two register values |
| `lw`, `sw` | Loading a word from memory or storing a word in memory |
| `beq` | Branching to another instruction if the two register values are equal |

The [top-level module](rtl/mips_cpu.sv) shows how the program counter, memories, multiplexers, sign extension, ALU control and branch logic connect to the three original modules.

## Following one instruction

I used the example below from the [array sum program](programs/array_sum.hex) to explain why the writeback multiplexer is needed.

```asm
lw  r5, 0(r3)
add r1, r1, r5
```

On the first iteration, `r3` holds 16. The ALU adds the offset of 0 to this and gives an output of 16. However, 16 is just the address of the first element in the array. The actual value stored at that address is 7.

![Reading the first array element and writing it into r5](docs/figures/load.svg)

For `lw`, the control unit sets `mem_to_reg` to 1 so the value written into `r5` comes from the data memory. If the ALU output were written back directly, the processor would end up adding the address to the sum.

For the very next instruction, `mem_to_reg` is 0 as the result of the addition is already available at the ALU output. Both instructions write to the register file, but the data comes from two different places.

## Testing and results

I used two programs to check the processor. The first adds up the values in an array. The second generates the first ten terms of the Fibonacci sequence. Both use `beq` to control the loop.

| Program | Input | Values stored in data memory | Trace |
|---|---|---|---|
| Array sum | 7, −2, 9, 4 | **18** at byte address 64 | [27 steps](examples/array_sum.txt) |
| Fibonacci | Starting values 0 and 1 | **0, 1, 1, 2, 3, 5, 8, 13, 21, 34** at byte addresses 64 to 100 | [88 steps](examples/fibonacci.txt) |

The [testbench](sim/tb.sv) checks the contents of memory against the expected results. I also included separate tests for AND, OR, negative offsets, writes to register zero, the last valid memory address and six cases where the processor should raise a fault.

Both programs end with a branch to the same instruction. Each trace includes one execution of this branch and excludes reset.

## Running the simulation

I used Verilator for the simulation. On a Mac with Homebrew and the Xcode Command Line Tools installed, open a terminal in the folder containing the [Makefile](Makefile) and run the following.

```sh
brew install verilator
make test
```

With Verilator 5, GNU Make and a C++ toolchain already installed, start with `make test`.

| Command | Purpose |
|---|---|
| `make sum` | Print each instruction executed by the array sum program |
| `make fib` | Print each instruction executed by the Fibonacci program |
| `make test` | Run both programs and all the additional checks |
| `make lint` | Check the SystemVerilog files for errors and warnings |
| `make clean` | Remove the local build and generated waveform |

Each simulation generates a new `cpu.vcd` file which can be opened in GTKWave. The saved [array sum waveform](examples/array_sum.vcd) is included so the results can also be viewed without compiling the project.

## My notes

I split the explanations into four parts so I could refer back to a particular section without having to go through the entire design again.

1. [Processor design](docs/datapath.md) covers the instruction formats, control signals, multiplexers and the reasoning behind each connection.
2. [Assembly programs](docs/programs.md) goes through the register values, memory addresses and branch offsets for both loops.
3. [Simulation and waveforms](docs/simulation.md) follows the load and add instructions above across two rising clock edges.
4. [Changing the program](docs/practice.md) looks at what happens when an input, an ALU operation or a branch offset is changed.

## Scope

This is a seven-instruction subset of MIPS. Memory accesses are word-aligned, arithmetic wraps at 32 bits and there is no branch delay slot. The processor has only been tested in simulation. The 10 ns clock period is a testbench setting.

The original control unit, register file and ALU were part of my coursework. I used AI assistance for the integration, test programs, verification and documentation in this extension.
