[Overview](../README.md) · [Previous — programs](programs.md) · [Next — experiments](practice.md)

# How I tested the processor

For the array program I expected the CPU to store 7 − 2 + 9 + 4 = **18** at byte address 64. I checked the word at that address and recorded what the processor did on each cycle. The [text trace](../examples/array_sum.txt) shows which instruction ran and the values it used. The waveform lets me check when those values actually changed.

## How to run one test

Open the whole project folder in VS Code. Use **Terminal → New Terminal**. Run `ls` and look for `Makefile`, `rtl`, `sim` and `programs` in that directory.

On macOS, `xcode-select -p` checks whether a developer toolchain is available. If it is missing, run `xcode-select --install`. With Homebrew installed, use `brew install verilator`. On a machine with the tools already installed, run these commands.

```sh
verilator --version
make lint
make sum
```

I used Verilator 5 to simulate the SystemVerilog design. The [Makefile](../Makefile) builds an executable called `build/Vtb`. Verilator generates C++ during the build, which is why the terminal shows C++ compiler commands. The design files are in `rtl/` and the testbench is in `sim/`.

## How I read a trace line

I used step 6 because it involves three different numbers for three different purposes. The CPU fetches an instruction from address 20, reads data from address 16 and writes the value 7 to a register.

| Column | Step 6 | Meaning |
|---|---|---|
| Step | 6 | Sixth instruction executed after reset |
| PC | `14` | Hex byte address, equal to decimal 20 |
| Word | `8c650000` | Instruction being executed |
| Next | `18` | PC immediately after the edge, in hex |
| Effect | `lw    r5 <- 7 from byte 16` | Register 5 receives the word read at decimal address 16 |

I kept the step number and the PC in separate columns because the same instruction runs several times. At steps 6 and 11 the PC is `0x14` in both cases. The first load reads 7 from address 16. By step 11 the program has increased `r3` by four, so the same load reads −2 from address 20.

## Checking the load and the following add

![Selected signals from 45 to 95 ns in the array sum simulation](figures/timing.svg)

I used the [array sum waveform](../examples/array_sum.vcd) to check that `r5` receives 7 before the next instruction uses it. The VCD file (Value Change Dump) records signal changes against simulation time. In the diagram, I show the PC in hexadecimal and the data values in signed decimal.

1. **At 60 ns**, the PC is `0x14`. The ALU has calculated byte address 16 and `mem_read` is high. Memory has supplied 7 to `write_data`. Register `r5` still holds its previous value.
2. **At 65 ns**, the rising edge writes 7 into `r5` and advances the PC to `0x18`. The add now has inputs 0 and 7. The value on `write_data` stays at 7, although the ALU now supplies it.
3. **At 75 ns**, the rising edge writes 7 into `r1`. The PC advances to `0x1c` and the ALU calculates the next pointer, 16 + 4 = 20.

The flat section of `write_data` across 65 ns is easy to misread. I checked `write_reg` as well because the first 7 goes to `r5` and the second goes to `r1`. During a branch, `reg_write` is low, so the value on `write_data` has no effect.

The initial zero in `r5` is specific to this simulation. The design only guarantees a constant zero for `r0`. To see which instruction produced a write, place the cursor just before the rising edge. At the edge itself the viewer may already show the next instruction.

### Inspect the raw waveform

Open the saved VCD file with a waveform viewer such as GTKWave, or open the `cpu.vcd` created by your last simulation. Expand `tb → cpu` and add the following signals in groups.

| Question | Signals under cpu |
|---|---|
| Which instruction is running? | `clk`, `reset`, `pc`, `instruction`, `next_pc` |
| What is the ALU doing? | `a`, `reg_b`, `operand_b`, `alu_ctrl`, `alu_result` |
| Where did the value go? | `mem_read`, `mem_write`, `reg_write`, `write_reg`, `write_data` |
| Why did the loop repeat? | `branch`, `zero`, `immediate`, `take_branch`, `branch_target` |
| Did anything go wrong? | `valid_opcode`, `valid_funct`, `bad_address`, `fault` |

Expand `rf` under `cpu` to add `registers[1]` and `registers[5]`. Set the data display to signed decimal to see −2. If the viewer displays picoseconds, 65 ns equals 65,000 ps.

In the array trace, I used three more points to check the end of the loop. At 250 ns the comparison succeeds. At 260 ns the store has address 64 and data 18 at its inputs. The write takes place at 265 ns. By 270 ns the PC is `0x28` and the final branch points back to itself.

## How I organised the testbench

I used two `initial` blocks in [sim/tb.sv](../sim/tb.sv). They both start at time zero. One toggles the clock every 5 ns, giving a 10 ns period. The other selects a test and supplies its input data. To follow the order of execution, start at the last `initial` block. The Makefile passes `+sum` or `+fib` to run one program. With neither argument, the testbench runs all the checks.

| Code | Job |
|---|---|
| `test_sum` and `test_fibonacci` | Load instruction words with `$readmemh`, initialise data, run a program and check its outputs. |
| `restart` | Hold reset for a rising edge, then release it on a falling edge. |
| `run_to` | Execute instructions, fail on a fault, check the final self-branch and time out after 150 steps. |
| `print_step` | Report the active signals before the clocked updates take effect. Enabled by `+trace`. |
| `check_word` | Compare a stored word to its expected value. Its argument is a word index, but its error message reports a byte address. |
| `test_registers` | Run a short sequence covering AND, OR, a negative offset, r0 and the final valid word at byte 252. |
| `check_fault` | Inject a bad instruction, check the fault and frozen PC, then check word 0 and the two registers targeted by these cases. |

I put the repeated operations in `task automatic` blocks so each call has its own local variables. At the rising edge, `print_step` reads the signals before the scheduled register updates take effect. I wait until the falling edge to check the saved result. This gives the writes time to complete.

In `check_word`, I used `!==` to compare the actual and expected values. In a four-state simulator, this also catches an unknown bit when the expected bit is known.

## What the tests check

I used `make test` to check the stored sum and all ten Fibonacci terms. Before running either program, I filled the output locations with all ones. This matters for the first Fibonacci term. If its location already contained zero, a missing store could go unnoticed.

I also checked the last valid word at byte address 252, then used six deliberately invalid instructions to check `fault`.

| Test | Why I used it |
|---|---|
| Unsupported opcode | Check the main decoder rejects an unknown instruction. |
| Unsupported R-type function | Check that a recognised opcode alone cannot enable a register write. |
| Load and store at byte 2 | Check both accesses fail when the address is misaligned. |
| Load and store at byte 256 | Check both accesses fail just beyond the last word. |

For each case I checked that the PC stayed at zero and that `dmem[0]`, `r2` and `r3` kept their previous values. The invalid addresses would select word zero if the CPU only used address bits 7–2. The invalid loads target `r2` and the invalid R-type instruction targets `r3`. This explains the faults at the end of the [full simulation](../examples/cpu.vcd).

These tests cover specific inputs. They cannot establish that every possible instruction word behaves correctly. The 10 ns clock period controls simulation time. Measuring the maximum clock frequency on hardware would require a separate timing analysis.

## If you get stuck

| Symptom | First check |
|---|---|
| No Makefile or missing hex file | Run from the project root, where both `Makefile` and `programs/` are visible. |
| Verilator or C++ compiler missing | Check `verilator --version`, `make --version` and `c++ --version`. Install any missing tools. |
| Old compiler paths after moving the folder | Run `make clean`, then `make test`. |
| Trace stops at the wrong PC | Find the last branch in the trace. Compute the target from PC + 4, then add four times the signed offset. |
| A word contains −1 instead of the expected result | The testbench initially fills output slots with all ones. Check whether the store executed and where it wrote. |
| `fault` is high | Look at the validity flags, the full address and its two low bits. If inspecting `make test`, check whether you are in the deliberate fault cases. |

[Next — make a prediction and change the program](practice.md)
