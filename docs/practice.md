[Overview](../README.md) · [Previous — simulation](simulation.md)

# Checking why the array sum changes

The original program adds 7, −2, 9 and 4 and stores **18 at byte 64**. To check where a different result comes from, I compare the trace from `make sum` with the [original run](../examples/array_sum.txt). I look for the first step where a register value or the next PC changes.

Each example below changes one thing in a copy of the project. I keep the expected result at 18 for the first run so the testbench reports the difference. The useful part of the error starts with `At byte 64`. Each example assumes the original files have been restored.

## 1. Changing one input

In [test_sum](../sim/tb.sv), the second array element is stored in `cpu.dmem[5]`. Changing `cpu.dmem[5] = -2;` to `cpu.dmem[5] = -5;` changes the value at byte 20. The instructions stay the same.

<details>
<summary>Which register changes first and what is the new sum?</summary>

| Step | Operation | Original value | New value |
|---:|---|---:|---:|
| 11 | Load the word at byte 20 into `r5` | −2 | −5 |
| 12 | Add `r5` to `r1` | 5 | 2 |
| 17 | Add 9 to `r1` | 14 | 11 |
| 22 | Add 4 to `r1` | 18 | 15 |

The first difference occurs at the load. By the time the CPU reaches the addition at step 12, `r5` already holds −5. The program still runs for 27 steps because the branch compares the addresses in `r3` and `r4`. Neither address depends on the values in the array.

The expected message is `At byte 64 expected 18, got 15`. I can check the new calculation by changing `check_word(16, 18);` to `check_word(16, 15);` and running `make sum` again. Both the input and the expected value need restoring afterwards.

</details>

## 2. Changing the addition to a subtraction

At PC `0x18` in [array_sum.hex](../programs/array_sum.hex), the instruction `00250820` adds `r5` to `r1`. For `sub r1,r1,r5` I need the same two operands and the same destination. Both instructions are R-type, so only the function field changes.

| Field | opcode | rs | rt | rd | shift | function |
|---|---|---|---|---|---|---|
| Original | `000000` | `00001` | `00101` | `00001` | `00000` | `100000` |
| New | `000000` | `00001` | `00101` | `00001` | `00000` | `100010` |

From the [ALU control table](datapath.md), the function for subtraction is `100010`, or `0x22`. Changing bit 1 gives the machine word `00250822`. Changing the assembly comment alone would leave the original addition in instruction memory.

<details>
<summary>What happens when the second number is negative?</summary>

The four lines with PC `18` in the `make sum` trace show how the result builds up.

| Step | Arithmetic | r1 |
|---:|---|---:|
| 7 | 0 − 7 | −7 |
| 12 | −7 − (−2) | −5 |
| 17 | −5 − 9 | −14 |
| 22 | −14 − 4 | −18 |

At step 12 the result increases by 2 because the second operand is negative. The final message should be `At byte 64 expected 18, got -18`. The corresponding check for this version is `check_word(16, -18);`. The original program uses `00250820` and expects 18.

</details>

## 3. Getting the right sum but missing the store

For this example I keep the original data and arithmetic. At PC `0x10` in [array_sum.hex](../programs/array_sum.hex), changing `10640004` to `10640005` increases the branch offset by one word.

<details>
<summary>Where does the branch land and why is the result −1?</summary>

At step 22, `r1` still contains 18. The difference appears at step 25, when the branch is taken for the first time.

| Branch offset | Target calculation | Instruction reached |
|---:|---|---|
| 4 | `0x14 + 4 × 4 = 0x24` | `sw r1,64(r0)` |
| 5 | `0x14 + 5 × 4 = 0x28` | `beq r0,r0,-1` |

The modified branch skips the store. Before execution the testbench sets `cpu.dmem[16] = '1;`, which fills all 32 bits with ones. The signed decimal value of this word is −1. Since nothing overwrites it, the check reports `At byte 64 expected 18, got -1`.

This is why I check the contents of data memory even when the trace shows the correct sum in `r1`. The expected value stays at 18. Restoring `10640004` puts the store back on the execution path. With all the original files restored, `make test` should print four PASS lines.

</details>

## Comparing a store with a load

For `sw r1,64(r0)`, the ALU adds 0 and 64 to get the address. The value 18 travels from `r1` to the data input of memory. These two paths explain how the CPU can use an offset for the calculation while still passing the contents of a register to memory.

For `lw r1,64(r0)`, the ALU calculates the same address. The [main decoder](../rtl/mips_control_unit.sv) now sets `mem_write` low and `mem_read`, `mem_to_reg` and `reg_write` high. This lets the word at byte 64 travel back into `r1` at the rising edge.
