[Overview](../README.md) · [Next — the programs](programs.md)

# How I connected the datapath

I used two consecutive instructions from the [array sum](../programs/array_sum.hex) to explain how the processor works. The first instruction, `lw r5,0(r3)`, reads 7 from byte address 16. The second, `add r1,r1,r5`, needs that 7 immediately. This means the load has to finish writing to `r5` by the time the add starts.

In [mips_cpu.sv](../rtl/mips_cpu.sv), I use three signals to control a register write. This is what each one carries during the load.

| Name | Meaning during the first array load |
|---|---|
| `write_reg` | **Which register?** Register 5. This is a 5-bit index. |
| `write_data` | **What value?** The number 7. This is a 32-bit word. |
| `reg_write` | **Should the register file write?** Yes. This is a 1-bit request. |

## Why the control logic is combinational

In a single-cycle processor, a load has to fetch the instruction, decode it, calculate the address, read memory and write the result back within one clock cycle. I split [the top-level module](../rtl/mips_cpu.sv) into five sections so I could follow each of these operations in the code.

The program counter (PC) supplies the instruction address after a rising clock edge. As soon as the instruction changes, the control unit has to respond to its opcode. If I waited until the next rising edge to set the control signals, the load would already have used up its cycle. This is why I used combinational logic for the decoder, register reads, ALU and memory reads.

The PC, registers and memories hold values between instructions. At the next rising edge, the CPU updates the PC and carries out any enabled register or memory write. During the cycle, several calculations can happen in parallel. For example, the branch adder can calculate the target address while the ALU compares the registers.

### A short SystemVerilog key

| Code in this project | Read it as |
|---|---|
| `logic [31:0] a` | A 32-bit signal. Bit 31 is the most significant bit. |
| `logic [31:0] dmem [0:63]` | An array of 64 entries, each a 32-bit word. |
| `6'b100011`, `6'h23`, `6'd35` | Three spellings of the same six bits in binary, hexadecimal and decimal. |
| `wire [4:0] rs = instruction[25:21]` | A continuous connection to five bits of the instruction. |
| `assign y = s ? x1 : x0` | A multiplexer, or mux. Select `x1` if `s` is high, otherwise select `x0`. |
| `always_comb` with `=` | Recalculate combinational outputs when inputs change. Set every output on every path. |
| `always_ff @(posedge clk)` with `<=` | Sample the old values at the rising edge and schedule the stored values to update together. |
| `.result(alu_result)` | Connect a child module's port called `result` to the parent's signal called `alu_result`. |
| `.clk` | Shorthand for `.clk(clk)` when both sides use the same name. |

## 1. Fetch a word

I used a **byte address** for the PC. Every instruction in this design is 32 bits long, which is four bytes. Hence the first four instructions start at addresses 0, 4, 8 and 12.

```systemverilog
assign instruction = imem[pc[7:2]];
assign pc_plus_4   = pc + 32'd4;
```

At [step 6](../examples/array_sum.txt), the PC is `0x14`, or 20 in decimal. Since each entry in instruction memory contains a whole word, I need entry 20 ÷ 4 = 5. Selecting `pc[7:2]` drops the two low bits and gives me the six bits needed to select one of 64 words. I check the full address separately to catch values outside the memory.

I used separate instruction and data memories because this load needs both in the same cycle. The CPU fetches the instruction from `imem[5]` and reads the value 7 from `dmem[4]`. The two indices come from different addresses.

## 2. Decode the word and read registers

The processor receives a 32-bit instruction word. I split this word into fields according to the two formats used in the project.

| Format | Bits 31–26 | 25–21 | 20–16 | 15–11 | 10–6 | 5–0 |
|---|---|---|---|---|---|---|
| R-type | opcode 0 | rs | rt | rd | shift amount | function |
| I-type | opcode | rs | rt | upper 5 bits | middle 5 bits | lower 6 bits |

For the I-type instructions in this design, I treat bits 15–0 as **one signed immediate**. For R-type instructions, I use the function field to choose the ALU operation. The four register operations here use a shift amount of zero, so the decoder ignores those five bits.

The following two words show why the meaning of `rt` depends on the instruction.

| Field | `0x8c650000` | `0x00250820` |
|---|---|---|
| Assembly | `lw r5,0(r3)` | `add r1,r1,r5` |
| opcode | `100011` | `000000` |
| rs | `00011` → r3 | `00001` → r1 |
| rt | `00101` → r5, destination | `00101` → r5, source |
| Low 16 bits | offset = 0 | rd = r1, shift = 0, function = `0x20` |

I used two asynchronous read ports in the [register file](../rtl/mips_reg_file.sv) so the CPU can read `rs` and `rt` at the same time. The load only needs the value of `r3` to calculate the address. Its `rt` field tells the CPU where to put the result. The next instruction uses the same `rt` field to read that result from `r5`.

I also made both read ports return zero whenever they select `r0` and disabled writes to that register. This lets me clear a register with an instruction such as `add r1,r0,r0`.

### How I chose the control signals

For each instruction, I worked out which input each multiplexer should select and whether the CPU needed to write to a register or to memory. In the [control unit](../rtl/mips_control_unit.sv), I gave every output a default value before decoding the opcode. This ensures that a signal cannot retain the value it had for the previous instruction.

The table gives the actual outputs for each supported opcode. I kept the default zeros in the table even where either value would work.

| Instruction | reg_dst | alu_src | mem_to_reg | reg_write | mem_read | mem_write | branch | alu_op |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| R-type | 1 | 0 | 0 | 1 | 0 | 0 | 0 | `10` |
| lw | 0 | 1 | 1 | 1 | 1 | 0 | 0 | `00` |
| sw | 0 | 1 | 0 | 0 | 0 | 1 | 0 | `00` |
| beq | 0 | 0 | 0 | 0 | 0 | 0 | 1 | `01` |

For example, both `lw` and `sw` calculate an address by adding an offset to the base register. This gives `alu_src = 1` and `alu_op = 00` for both. For `lw`, I then need to read memory, select the data from memory and enable the register write. For `sw`, I only need to enable the memory write. Since `reg_write = 0` for a store, the value of `reg_dst` has no effect.

### The four main multiplexers

![Register file, operand selection, ALU, data memory and writeback paths](figures/routes.svg)

The orange connection shows why I took the store data directly from the second read port. During a store the ALU needs the offset on its second input, but memory still needs the register value. The diagram shows the two multiplexers that select the ALU operand and the writeback data. I also used multiplexers for the destination register number and the next PC.

| Mux output | Select signal | When 0 | When 1 |
|---|---|---|---|
| `write_reg` | `reg_dst` | rt | rd |
| `operand_b` | `alu_src` | reg_b | immediate |
| `next_pc` | `take_branch` | pc_plus_4 | branch_target |
| `write_data` | `mem_to_reg` | alu_result | read_data |

## 3. Select the ALU operation and the next PC

All four R-type instructions have opcode zero. The main control unit can identify an R-type instruction from the opcode alone. To distinguish an add from a subtract, I also need the function field. I used a separate [ALU decoder](../rtl/alu_control.sv) to convert `alu_op` and, where needed, the function field into the three-bit input to the [ALU](../rtl/mips_alu.sv).

| Instruction | alu_op | Function, if used | alu_ctrl | Calculation |
|---|---|---|---|---|
| lw, sw | `00` | ignored | `010` | base + offset |
| beq | `01` | ignored | `110` | rs value − rt value |
| add | `10` | `0x20` | `010` | A + B |
| sub | `10` | `0x22` | `110` | A − B |
| and | `10` | `0x24` | `000` | bitwise AND |
| or | `10` | `0x25` | `001` | bitwise OR |

### Why sign extension matters

```systemverilog
assign immediate = {{16{instruction[15]}}, instruction[15:0]};
```

The offset is 16 bits wide and the ALU inputs are 32 bits wide. To preserve a negative offset, I repeat bit 15 sixteen times and place those copies above the original 16 bits. A positive offset gets leading zeros and a negative offset gets leading ones.

| Original | Extended | Signed value |
|---|---|---:|
| `0x0004` | `0x00000004` | 4 |
| `0xfff8` | `0xfffffff8` | −8 |

I used `lw r2,-8(r1)` in the [testbench](../sim/tb.sv) to check this. With `r1 = 12`, the correct address is 12 − 8 = 4. If I filled the upper bits with zeros, the offset would be 65,528 and the resulting address would be outside data memory.

### How I implemented branch on equal

I used subtraction for `beq` because the result is zero when both registers hold the same value. An ordinary instruction can also set `zero`. For instance, the first instruction in the array program adds zero to zero. To prevent that instruction from taking a branch, I combined `zero` with the decoder's `branch` signal.

```systemverilog
assign branch_target = pc_plus_4 + (immediate << 2);
assign take_branch   = branch && zero;
assign next_pc       = take_branch ? branch_target : pc_plus_4;
```

The first time the CPU reaches `beq r3,r4,done` at `0x10`, it calculates 16 − 32. The result is non-zero, so the PC advances to `0x14`. After four iterations the comparison gives 32 − 32 = 0. The CPU now selects the branch target.

I added the signed offset to **PC + 4** because the branch displacement is measured from the following instruction. The displacement counts words, so I shifted it left by two to convert it to bytes. In this case the target is `0x14 + 4 × 4 = 0x24`. The offsets for `lw` and `sw` already count bytes, so I use them directly.

## 4. Read or write data memory

For a load, the selected memory word is available as soon as the address and read signal settle. For a store, I update memory on the rising edge. I used the last store in the array program, `sw r1,64(r0)`, to check the difference between the address and the data.

| Signal | Value | Why |
|---|---:|---|
| `a` | 0 | Base register r0 |
| `reg_b` | 18 | Saved sum from r1 |
| `operand_b` | 64 | Address offset selected by alu_src |
| `alu_result` | 64 | Destination byte address |
| `dmem[16]` after the edge | 18 | The store takes its data from reg_b |

If I connected the memory data input to `operand_b`, the processor would still calculate the correct address, but it would store **64** there instead of the sum **18**.

## 5. Write back and advance

During the first `lw r5,0(r3)`, the ALU output is **16**, the address. I set `mem_to_reg = 1` so the register file receives **7**, the word at that address. At the rising edge, `r5` takes the value 7 and the PC advances to `0x18`.

The next instruction is `add r1,r1,r5`. Here I set `mem_to_reg = 0` because the result I want is already at the ALU output. The register file supplies the old value of `r1` throughout the calculation. It only accepts the new sum at the next rising edge. This is why I can use `r1` as both a source and a destination without feeding the result straight back into the adder.

## Reset and faults

I used a synchronous reset. When `reset = 1` at a rising edge, the CPU sets the PC to zero and suppresses register and memory writes. The registers and data memory keep their contents. Each program therefore initialises every register it needs before reading its value, apart from the hardwired zero register.

I included three checks before allowing the processor to update its state.

- **Instruction encoding.** The main decoder checks the opcode. The ALU decoder checks the function field for R-type instructions, since opcode zero alone also matches unsupported functions.
- **Data address.** A word must start at a multiple of four between 0 and 252. The final word occupies bytes 252 to 255. Address 256 would select index zero through bits 7–2, so I check the full address whenever a load or store is requested.
- **Instruction address.** The PC starts at zero and changes in multiples of four. I check whether it has gone beyond 252 to prevent execution of a word selected by an out-of-range PC.

If any check fails, `fault` goes high. The PC holds its value and both writes are disabled. Reset returns the PC to address zero. If the instruction there is still invalid, the same fault occurs again.

[Next — trace both programs by hand](programs.md)
