// Combinational arithmetic logic unit. The output follows its inputs
// without waiting for a clock. Add and subtract keep the low 32 bits.
module mips_alu (
    input  logic [31:0] A, B,
    input  logic [2:0]  alu_ctrl,
    output logic [31:0] result,
    output logic        zero
);
    always_comb begin
        case (alu_ctrl)
            3'b000: result = A & B;  // bitwise AND
            3'b001: result = A | B;  // bitwise OR
            3'b010: result = A + B;
            3'b110: result = A - B;
            default: result = 32'd0;
        endcase
    end

    // zero can be high for any operation. Only beq uses it to change the PC.
    assign zero = (result == 32'd0);
endmodule
