`timescale 1ns / 1ps

module tb_ecg_deriv_square;

    localparam integer N_SAMPLES  = 3600;
    localparam integer CLK_PERIOD = 10; // 100 MHz

    reg                clk;
    reg                rst;
    reg  signed [15:0] s_axis_tdata;
    reg                s_axis_tvalid;
    wire               s_axis_tready;
    wire        [31:0] m_axis_tdata;
    wire               m_axis_tvalid;
    reg                m_axis_tready;

    reg signed [15:0] in_mem  [0:N_SAMPLES-1];
    reg        [31:0] exp_mem [0:N_SAMPLES-1];

    integer send_idx;
    integer recv_idx;
    integer err_count;

    ecg_deriv_square uut (
        .clk           (clk),
        .rst           (rst),
        .s_axis_tdata  (s_axis_tdata),
        .s_axis_tvalid (s_axis_tvalid),
        .s_axis_tready (s_axis_tready),
        .m_axis_tdata  (m_axis_tdata),
        .m_axis_tvalid (m_axis_tvalid),
        .m_axis_tready (m_axis_tready)
    );

    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    initial begin
        $readmemh("E:/ECG_Cardiac_Arrhythmia_Diagnostic_SoC/vectors/expected_m1.hex", in_mem);
        $readmemh("E:/ECG_Cardiac_Arrhythmia_Diagnostic_SoC/vectors/expected_m2.hex", exp_mem);
    end

    initial begin
        rst           = 1'b1;
        s_axis_tdata  = 16'sd0;
        s_axis_tvalid = 1'b0;
        m_axis_tready = 1'b1;
        send_idx      = 0;
        recv_idx      = 0;
        err_count     = 0;

        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        while (send_idx < N_SAMPLES) begin
            @(negedge clk);
            s_axis_tvalid = 1'b1;
            s_axis_tdata  = in_mem[send_idx];
            @(posedge clk);
            if (s_axis_tready)
                send_idx = send_idx + 1;
        end

        @(negedge clk);
        s_axis_tvalid = 1'b0;
        s_axis_tdata  = 16'sd0;

        repeat (10) @(posedge clk);

        $display("=============================================");
        $display("Module 2 Self-Checking Testbench Complete");
        $display("Samples Checked : %0d / %0d", recv_idx, N_SAMPLES);
        $display("Mismatches      : %0d", err_count);
        if (recv_idx == N_SAMPLES && err_count == 0)
            $display("RESULT: PASS (Bit-exact match with Python!)");
        else
            $display("RESULT: FAIL");
        $display("=============================================");
        $finish;
    end

    always @(posedge clk) begin
        if (!rst && m_axis_tvalid && m_axis_tready) begin
            if (recv_idx < N_SAMPLES) begin
                if (m_axis_tdata !== exp_mem[recv_idx]) begin
                    if (err_count < 10)
                        $display("MISMATCH @ %0d: DUT=0x%08h (%0d), EXP=0x%08h (%0d)",
                                 recv_idx, m_axis_tdata, m_axis_tdata,
                                 exp_mem[recv_idx], exp_mem[recv_idx]);
                    err_count = err_count + 1;
                end
                recv_idx = recv_idx + 1;
            end
        end
    end

endmodule