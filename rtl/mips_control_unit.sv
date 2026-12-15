// Decode bits 31:26 once. Each output drives a mux, a write/read enable,
// the branch decision or the smaller ALU decoder.
module mips_control_unit (
    input  logic [5:0] opcode,
    output logic reg_dst, alu_src, mem_to_reg, reg_write,
    output logic mem_read, mem_write, branch,
    output logic [1:0] alu_op,
    output logic valid_opcode
);
    always_comb begin
        // Give every output a value on every path to avoid inferring latches.
        // Each case only changes the signals needed by that instruction.
        reg_dst      = 0;
        alu_src      = 0;
        mem_to_reg   = 0;
        reg_write    = 0;
        mem_read     = 0;
        mem_write    = 0;
        branch       = 0;
        alu_op       = 2'b00;
        valid_opcode = 1;

        case (opcode)
            6'b000000: begin  // R-type. The function field selects the operation.
                reg_dst   = 1;
                reg_write = 1;
                alu_op    = 2'b10;
            end
            6'b100011: begin  // lw. Read the word at base + offset into rt.
                alu_src    = 1;
                mem_read   = 1;
                mem_to_reg = 1;
                reg_write  = 1;
            end
            6'b101011: begin  // sw. Write rt to memory and leave registers alone.
                alu_src   = 1;
                mem_write = 1;
            end
            6'b000100: begin  // beq. Ask for subtraction to test equality.
                branch = 1;
                alu_op = 2'b01;
            end
            default: valid_opcode = 0;
        endcase
    end
endmodule
