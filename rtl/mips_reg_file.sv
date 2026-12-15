// Two read ports let add r1,r1,r5 see both source values at once.
// One write port is enough because each instruction writes at most one register.
module mips_reg_file (
    input  logic        clk, reg_write,
    input  logic [4:0]  read_reg1, read_reg2, write_reg,
    input  logic [31:0] write_data,
    output logic [31:0] read_data1, read_data2
);
    // 32 entries need five address bits. Each entry holds a 32-bit word.
    logic [31:0] registers [0:31];

    // Reading r0 always gives zero, even if its storage was never initialised.
    assign read_data1 = (read_reg1 == 0) ? 32'd0 : registers[read_reg1];
    assign read_data2 = (read_reg2 == 0) ? 32'd0 : registers[read_reg2];

    // Until the rising edge, r1 still holds its old value. This is what
    // lets the same instruction use r1 as both a source and a destination.
    always_ff @(posedge clk) begin
        if (reg_write && write_reg != 0)
            registers[write_reg] <= write_data;
    end
endmodule
