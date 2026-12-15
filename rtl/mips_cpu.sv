// Top level. Start here to see how the five sections connect.
// All the combinational work below happens between the SAME two rising edges.
module mips_cpu (
    input  logic        clk, reset,
    output logic [31:0] pc, instruction, alu_result,
    output logic        fault
);
    // Two separate memories let the CPU fetch an instruction and read or
    // write a data word in one cycle. The testbench supplies the initial data.
    logic [31:0] imem [0:63];
    logic [31:0] dmem [0:63];

    // 1. Fetch -------------------------------------------------------------
    // PC counts bytes. Each array entry is four bytes, so PC 0x14 reads
    // imem[5]. At PC 256 the index would wrap to zero, but fault blocks execution.
    logic [31:0] pc_plus_4, next_pc;
    assign instruction = imem[pc[7:2]];
    assign pc_plus_4   = pc + 32'd4;

    always_ff @(posedge clk) begin
        if (reset)
            pc <= 32'd0;
        else if (!fault)
            pc <= next_pc;
    end

    // 2. Decode and read registers ----------------------------------------
    // The same bits have different uses in different instruction formats.
    // For lw r5,0(r3), rs is 3 (the base) and rt is 5 (the destination).
    wire [5:0] opcode = instruction[31:26];
    wire [4:0] rs     = instruction[25:21];
    wire [4:0] rt     = instruction[20:16];
    wire [4:0] rd     = instruction[15:11];
    wire [5:0] funct  = instruction[5:0];

    logic reg_dst, alu_src, mem_to_reg, reg_write, mem_read, mem_write, branch;
    logic [1:0] alu_op;
    logic [2:0] alu_ctrl;
    logic valid_opcode, valid_funct;
    logic [4:0] write_reg;
    logic [31:0] a, reg_b, write_data;

    mips_control_unit decoder (
        .opcode, .reg_dst, .alu_src, .mem_to_reg, .reg_write,
        .mem_read, .mem_write, .branch, .alu_op, .valid_opcode
    );

    alu_control decode_alu (
        .alu_op, .funct, .alu_ctrl, .valid_funct
    );

    // Mux 1. R-type writes rd. A load writes rt.
    assign write_reg = reg_dst ? rd : rt;

    mips_reg_file rf (
        .clk,
        .reg_write(reg_write && !reset && !fault),
        .read_reg1(rs), .read_reg2(rt),
        .write_reg, .write_data,
        .read_data1(a), .read_data2(reg_b)
    );

    // 3. Execute and choose the next instruction ---------------------------
    logic [31:0] immediate, operand_b, branch_target;
    logic zero, take_branch;

    // Copy bit 15 sixteen times. For example, 16'hfff8 stays -8 at 32 bits.
    assign immediate = {{16{instruction[15]}}, instruction[15:0]};

    // Mux 2. Loads and stores add a byte offset to a base register.
    // Register operations and beq use the second register instead.
    assign operand_b = alu_src ? immediate : reg_b;
    mips_alu alu (
        .A(a), .B(operand_b), .alu_ctrl, .result(alu_result), .zero
    );

    // Mux 3. beq uses the ALU to compare registers by subtraction.
    // The separate target adder converts the signed word offset to bytes.
    assign branch_target = pc_plus_4 + (immediate << 2);
    assign take_branch   = branch && zero;
    assign next_pc       = take_branch ? branch_target : pc_plus_4;

    // 4. Access data memory ------------------------------------------------
    logic [31:0] read_data;
    assign read_data = mem_read ? dmem[alu_result[7:2]] : 32'd0;

    // The testbench also preloads dmem, so this array has more than one
    // procedural writer. Use a clocked always block for the CPU's store.
    always @(posedge clk) begin
        if (mem_write && !reset && !fault)
            dmem[alu_result[7:2]] <= reg_b;
    end

    // 5. Write back --------------------------------------------------------
    // Mux 4. For lw the ALU output is an address, so write the memory
    // contents to the register. R-type instructions write the ALU output.
    assign write_data = mem_to_reg ? read_data : alu_result;

    // Check full byte addresses before the array index discards high bits.
    // The ALU can produce any 32-bit value for ordinary arithmetic.
    logic bad_address;
    assign bad_address = (mem_read || mem_write) &&
                         (alu_result > 32'd252 || alu_result[1:0] != 0);
    assign fault = (pc > 32'd252) || !valid_opcode || !valid_funct || bad_address;
endmodule
