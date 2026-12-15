// Simulation only. This module supplies the clock, loads the programs and
// checks what the CPU actually stored. It is separate from the hardware.
module tb;
    logic clk;
    logic reset;
    logic [31:0] pc, instruction, alu_result;
    logic fault;

    mips_cpu cpu (.clk, .reset, .pc, .instruction, .alu_result, .fault);

    // The Makefile sets one time unit to 1 ns. Two toggles make a 10 ns cycle.
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Hold reset across one rising edge. Release it on the falling edge
    // so the CPU has a stable reset value when it next samples its inputs.
    task automatic restart;
        reset = 1;
        @(negedge clk);
        reset = 0;
    endtask

    // Read the signals just before the rising edge updates the PC and data.
    // Addresses in the PC columns are hex. Data values are signed decimal.
    task automatic print_step(input integer step);
        string operation;
        $write("%3d   %02h   %08h   %02h    ", step, pc[7:0], instruction,
               cpu.next_pc[7:0]);
        if (cpu.branch) begin
            $write("beq   %0d == %0d", $signed(cpu.a), $signed(cpu.reg_b));
            if (cpu.take_branch) $display("  (taken)");
            else                 $display("  (fall through)");
        end else if (cpu.mem_write) begin
            $display("sw    byte %0d <- %0d", alu_result, $signed(cpu.reg_b));
        end else if (cpu.mem_read) begin
            $display("lw    r%0d <- %0d from byte %0d", cpu.write_reg,
                     $signed(cpu.write_data), alu_result);
        end else begin
            // This case only labels the trace. The CPU computes the result.
            case (cpu.alu_ctrl)
                3'b000: operation = "and";
                3'b001: operation = "or ";
                3'b010: operation = "add";
                3'b110: operation = "sub";
                default: operation = "???";
            endcase
            $display("%s   r%0d <- %0d  (A=%0d, B=%0d)", operation, cpu.write_reg,
                     $signed(cpu.write_data), $signed(cpu.a), $signed(cpu.operand_b));
        end
    endtask

    // The last instruction branches to itself. Execute it once to check
    // that it holds the PC. A broken loop cannot keep the test running forever.
    task automatic run_to(input logic [31:0] final_pc);
        logic last;
        if ($test$plusargs("trace"))
            $display("Step  PC   Word       Next  Effect (decimal values and byte addresses)");
        for (int step = 1; step <= 150; step++) begin
            @(posedge clk);
            if (fault !== 0)
                $fatal(1, "Fault at PC=%h, word=%h", pc, instruction);
            if ($test$plusargs("trace"))
                print_step(step);
            last = (pc == final_pc);
            @(negedge clk);
            if (last) begin
                if (pc !== final_pc)
                    $fatal(1, "Expected self-branch at PC=%h", final_pc);
                return;
            end
        end
        $fatal(1, "Timeout at PC=%h", pc);
    endtask

    task automatic check_word(input integer index, input logic [31:0] expected);
        if (cpu.dmem[index] !== expected)
            $fatal(1, "At byte %0d expected %0d, got %0d", index*4,
                   $signed(expected), $signed(cpu.dmem[index]));
    endtask

    // Each program has its own inputs. No register setup by the testbench.
    task automatic test_sum;
        $readmemh("programs/array_sum.hex", cpu.imem, 0, 10);
        cpu.dmem[0] = 4;    // bytes per word
        cpu.dmem[1] = 16;   // first element's byte address
        cpu.dmem[2] = 32;   // stop before this byte address
        cpu.dmem[4] = 7;
        cpu.dmem[5] = -2;
        cpu.dmem[6] = 9;
        cpu.dmem[7] = 4;
        cpu.dmem[16] = '1;  // a missing store must fail the check

        restart();
        run_to(32'h28);
        check_word(16, 18);
        $display("PASS array sum = %0d", $signed(cpu.dmem[16]));
    endtask

    task automatic test_fibonacci;
        integer expected [0:9];
        expected = '{0,1,1,2,3,5,8,13,21,34};
        $readmemh("programs/fibonacci.hex", cpu.imem, 0, 14);
        cpu.dmem[0] = 1;   // second term and counter decrement
        cpu.dmem[1] = 10;  // number of terms
        cpu.dmem[2] = 4;   // bytes per word
        cpu.dmem[3] = 64;  // first output byte address
        for (int i = 16; i < 26; i++) cpu.dmem[i] = '1;

        restart();
        run_to(32'h38);
        for (int i = 0; i < 10; i++) check_word(16+i, expected[i]);
        $write("PASS Fibonacci =");
        for (int i = 0; i < 10; i++) $write(" %0d", cpu.dmem[16+i]);
        $display("");
    endtask

    // Small cases cover the instructions and boundaries the loops miss.
    task automatic test_registers;
        cpu.dmem[0] = 12;
        cpu.dmem[1] = 10;
        cpu.imem[0] = 32'h8c010000; // lw  r1,0(r0)     r1 = 12
        cpu.imem[1] = 32'h8c22fff8; // lw  r2,-8(r1)    byte 4, dmem[1] = 10
        cpu.imem[2] = 32'h00221824; // and r3,r1,r2     1100 & 1010 = 1000
        cpu.imem[3] = 32'h00222025; // or  r4,r1,r2     1100 | 1010 = 1110
        cpu.imem[4] = 32'h00220020; // add r0,r1,r2     write must be ignored
        cpu.imem[5] = 32'hac030040; // sw  r3,64(r0)
        cpu.imem[6] = 32'hac0400fc; // sw  r4,252(r0)   last aligned word
        cpu.imem[7] = 32'h8c0500fc; // lw  r5,252(r0)
        cpu.imem[8] = 32'hac050044; // sw  r5,68(r0)
        cpu.imem[9] = 32'h1000ffff; // beq r0,r0,-1
        restart();
        run_to(32'h24);
        check_word(16, 8);
        check_word(63, 14);
        check_word(17, 14);
        $display("PASS AND, OR, negative offset, r0 and last word");
    endtask

    // After test_registers, r2 and r3 contain known values. The bad loads
    // target r2, the bad R-type targets r3 and the bad stores alias word 0.
    task automatic check_fault(input logic [31:0] bad_word);
        logic [31:0] old_word, old_r2, old_r3;
        old_word = cpu.dmem[0];
        old_r2 = cpu.rf.registers[2];
        old_r3 = cpu.rf.registers[3];
        cpu.imem[0] = bad_word;
        restart();
        @(negedge clk);
        if (fault !== 1 || pc !== 0)
            $fatal(1, "Expected fault and frozen PC for %h", bad_word);
        check_word(0, old_word);
        if (cpu.rf.registers[2] !== old_r2 || cpu.rf.registers[3] !== old_r3)
            $fatal(1, "Instruction %h changed a register during a fault", bad_word);
    endtask

    initial begin
        $dumpfile("cpu.vcd");
        $dumpvars(0, tb);
        if ($test$plusargs("sum"))
            test_sum();
        else if ($test$plusargs("fib"))
            test_fibonacci();
        else begin
            test_sum();
            test_fibonacci();
            test_registers();
            check_fault(32'hffffffff); // unsupported opcode
            check_fault(32'h0022183f); // unsupported function
            check_fault(32'h8c020002); // misaligned load
            check_fault(32'h8c020100); // load beyond memory
            check_fault(32'hac020002); // misaligned store
            check_fault(32'hac020100); // store beyond memory
            $display("PASS six fault cases");
        end
        $finish;
    end
endmodule
