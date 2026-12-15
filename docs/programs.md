[← Project overview](../README.md)

# How the two programs work

I used the array sum to check how the processor reads a value from memory, adds it to a register and stores the final result. Fibonacci also uses a loop, but each calculation depends on the previous two terms. This makes the order of the register writes important.

The [testbench](../sim/tb.sv) loads each program into instruction memory (`imem`) and places its inputs in data memory (`dmem`). In the hex files, the eight digits on the left are the instruction. I included the assembly after `//` as a comment so I can see what each word does.

I use hexadecimal for the program counter (PC) and decimal for the data addresses. Both count bytes. Each memory entry holds a 32-bit word, which takes up four bytes, so byte address 16 corresponds to array index 4.

## 1. Adding four numbers

[array_sum.hex](../programs/array_sum.hex) · [27-step trace](../examples/array_sum.txt) · `make sum`

The first four instructions initialise the registers. I can set the sum to zero by adding `r0` to itself. For the other three registers, I need the values 4, 16 and 32. Since this processor has no instruction to load a constant directly, I put those values in data memory and used `lw` to read them.

| Register | Role | Starting value | Source |
|---|---|---:|---|
| `r1` | Running sum | 0 | `add r1,r0,r0` |
| `r2` | Bytes per word | 4 | Byte 0, `dmem[0]` |
| `r3` | Address of current element | 16 | Byte 4, `dmem[1]` |
| `r4` | Address just past the last element | 32 | Byte 8, `dmem[2]` |
| `r5` | Current element | First load gives 7 | Bytes 16–28 in steps of 4, `dmem[4]` through `dmem[7]` |

In this pseudocode, `word_at(address)` reads a word at a byte address.

```text
sum = 0
pointer = 16
while pointer != 32
    value = word_at(pointer)      # lw  at PC 0x14
    sum = sum + value             # add at PC 0x18
    pointer = pointer + 4         # add at PC 0x1c
store_word(64, sum)               # sw  at PC 0x24
```

### Loading the first array element

At PC `0x14`, the CPU fetches `imem[5]`. Its contents are `0x8c650000`, which encodes `lw r5,0(r3)`.

| Opcode [31:26] | Base register [25:21] | Destination [20:16] | Offset [15:0] |
|---|---|---|---|
| `100011` = lw | `00011` = r3 | `00101` = r5 | `0000 0000 0000 0000` = 0 |

The zero in `0(r3)` is the offset. Since `r3` contains 16, the ALU calculates an address of `16 + 0 = 16`. I therefore expect the register file to receive the data at `dmem[16 / 4]`, which is **7**. At the rising edge, the CPU writes 7 to `r5` and advances the PC to `0x18`. The next instruction adds 7 to the running sum.

### Values after each addition

I traced `r3` alongside the sum because it determines both which element gets loaded and when the loop ends.

| Byte address in r3 | Loaded into r5 | r1 after add | Next r3 |
|---:|---:|---:|---:|
| 16 | 7 | 7 | 20 |
| 20 | −2 | 5 | 24 |
| 24 | 9 | 14 | 28 |
| 28 | 4 | 18 | 32 |

On the second pass the sum drops from 7 to 5. The waveform shows `0xfffffffe` for the second element because this is how −2 is represented in 32-bit two’s complement.

After the fourth addition, `r3` and `r4` both contain 32. The next time the CPU reaches `beq r3,r4,done` at `0x10`, it branches to `0x24`. The store writes **18** to byte 64, or `dmem[16]`.

**Why I used 32 as the end address.** The last element starts at byte 28. The branch checks the pointer before the load, so using 28 as the end address would skip the final 4 and leave the sum at 14.

## 2. Storing ten Fibonacci numbers

[fibonacci.hex](../programs/fibonacci.hex) · [88-step trace](../examples/fibonacci.txt) · `make fib`

For Fibonacci, I keep two consecutive terms in `r1` and `r2`. I store `r1` at the start of each pass so that the first word written to memory is 0. The loop then calculates the next pair.

| Register | Role | Starting value | Source |
|---|---|---:|---|
| `r1` | Current term | 0 | `add r1,r0,r0` |
| `r2` | Next term | 1 | Byte 0, `dmem[0]` |
| `r3` | Counter decrement | 1 | Byte 0, `dmem[0]` |
| `r4` | Terms left to store | 10 | Byte 4, `dmem[1]` |
| `r5` | Bytes per word | 4 | Byte 8, `dmem[2]` |
| `r6` | Output address | 64 | Byte 12, `dmem[3]` |
| `r7` | Temporary sum | First add gives 1 | `r1 + r2` |

```text
current = 0
next = 1
pointer = 64
remaining = 10
while remaining != 0
    store_word(pointer, current)  # PC 0x1c
    temp = current + next         # PC 0x20
    current = next                # PC 0x24, add r1,r2,r0
    next = temp                   # PC 0x28, add r2,r7,r0
    pointer = pointer + 4         # PC 0x2c
    remaining = remaining - 1     # PC 0x30
```

I used `add r1,r2,r0` to copy `r2` into `r1` because adding zero leaves the value unchanged. I calculate the sum in `r7` first. This preserves the result while the copy overwrites the old value of `r1`.

| Pass | Pair before store (r1, r2) | Byte address | Stored value | Pair after updates | Remaining |
|---:|---|---:|---:|---|---:|
| 1 | (0, 1) | 64 | 0 | (1, 1) | 9 |
| 2 | (1, 1) | 68 | 1 | (1, 2) | 8 |
| 3 | (1, 2) | 72 | 1 | (2, 3) | 7 |
| 4 | (2, 3) | 76 | 2 | (3, 5) | 6 |
| 10 | (34, 55) | 100 | 34 | (55, 89) | 0 |

The ten words in `dmem[16]` through `dmem[25]` are **0, 1, 1, 2, 3, 5, 8, 13, 21, 34**. The final pair (55, 89) stays in the registers because the counter reaches zero before another store.

If I copied `r2` into `r1` before calculating the sum, the starting pair (0, 1) would become (1, 1). The adder would then produce 2 instead of 1. Repeating this would double the second term each time, giving 0, 1, 2, 4, 8.

## How the loops jump backwards

I used `beq r0,r0` to return to the start of each loop because the two operands are always equal. To calculate the signed 16-bit offset, I measure the distance from the **following** instruction, then divide by four to convert bytes to words.

```text
offset = (target_PC − (branch_PC + 4)) / 4
```

| Program | Branch PC | PC + 4 | Target PC | Offset in words | Encoded offset |
|---|---|---|---|---:|---|
| Array exit | `0x10` | `0x14` | `0x24` | +4 | `0004` |
| Array repeat | `0x20` | `0x24` | `0x10` | −5 | `fffb` |
| Fibonacci exit | `0x18` | `0x1c` | `0x38` | +7 | `0007` |
| Fibonacci repeat | `0x34` | `0x38` | `0x18` | −8 | `fff8` |

For Fibonacci, the backward jump covers 32 bytes. Sign-extending `fff8` gives −8, and shifting left by two gives −32. Adding that to `0x38` lands at `0x18`.

Both programs end with `1000ffff`, a branch with offset −1. That cancels the normal four-byte advance and keeps the PC on the same instruction. The [testbench](../sim/tb.sv) recognises that address and checks memory.

[Next — match the trace to the waveform](simulation.md)
