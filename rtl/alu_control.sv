// The main decoder gives a two-bit instruction family (alu_op).
// This decoder turns it into the three-bit operation the ALU understands.
module alu_control (
    input  logic [1:0] alu_op,
    input  logic [5:0] funct,
    output logic [2:0] alu_ctrl,
    output logic       valid_funct
);
    always_comb begin
        valid_funct = 1;
        alu_ctrl = 3'b010;
        case (alu_op)
            2'b00: alu_ctrl = 3'b010;  // lw or sw use addition
            2'b01: alu_ctrl = 3'b110;  // beq uses subtraction
            2'b10: begin
                // Only R-type has a function field. For the other formats
                // these six bits belong to the immediate and must be ignored.
                case (funct)
                    6'h20: alu_ctrl = 3'b010;  // add
                    6'h22: alu_ctrl = 3'b110;  // sub
                    6'h24: alu_ctrl = 3'b000;  // and
                    6'h25: alu_ctrl = 3'b001;  // or
                    default: valid_funct = 0;
                endcase
            end
            default: valid_funct = 0;
        endcase
    end
endmodule
