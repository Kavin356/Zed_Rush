`timescale 1ns / 1ps

module tb_ecg_bandpass_filter;

    localparam integer N_SAMPLES = 3600;
    localparam integer CLK_PERIOD = 10; // 100 MHz PL clock (10 ns period)

    reg               clk;
    reg               rst;
    reg  signed [15:0] s_axis_tdata;
    reg               s_axis_tvalid;
    wire              s_axis_tready;
    wire signed [15:0] m_axis_tdata;
    wire              m_axis_tvalid;
    reg               m_axis_tready;

    // Memories to hold golden input and expected output vectors
    reg signed [15:0] ecg_in_mem   [0:N_SAMPLES-1];
    reg signed [15:0] exp_m1_mem   [0:N_SAMPLES-1];

    integer send_idx;
    integer recv_idx;
    integer err_count;

    // Instantiate Unit Under Test (UUT)
    ecg_bandpass_filter uut (
        .clk           (clk),
        .rst           (rst),
        .s_axis_tdata  (s_axis_tdata),
        .s_axis_tvalid (s_axis_tvalid),
        .s_axis_tready (s_axis_tready),
        .m_axis_tdata  (m_axis_tdata),
        .m_axis_tvalid (m_axis_tvalid),
        .m_axis_tready (m_axis_tready)
    );

    // 100 MHz clock generation
    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // Load hex files (use forward slashes in Vivado on Windows)
    initial begin
        $readmemh("E:/ECG_Cardiac_Arrhythmia_Diagnostic_SoC/vectors/ecg_in.hex", ecg_in_mem);
        $readmemh("E:/ECG_Cardiac_Arrhythmia_Diagnostic_SoC/vectors/expected_m1.hex", exp_m1_mem);
    end

    // Stimulus process
    initial begin
        rst           = 1'b1;
        s_axis_tdata  = 16'sd0;
        s_axis_tvalid = 1'b0;
        m_axis_tready = 1'b1; // Keep downstream ready
        send_idx      = 0;
        recv_idx      = 0;
        err_count     = 0;

        // Hold reset for 5 clock cycles
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        // Stream all N_SAMPLES with valid/ready handshaking
        while (send_idx < N_SAMPLES) begin
            @(negedge clk);
            s_axis_tvalid = 1'b1;
            s_axis_tdata  = ecg_in_mem[send_idx];
            @(posedge clk);
            if (s_axis_tready) begin
                send_idx = send_idx + 1;
            end
        end

        // Deassert valid after last sample
        @(negedge clk);
        s_axis_tvalid = 1'b0;
        s_axis_tdata  = 16'sd0;

        // Wait for last output to be checked
        repeat (10) @(posedge clk);

        $display("=============================================");
        $display("Module 1 Self-Checking Testbench Complete");
        $display("Samples Checked : %0d / %0d", recv_idx, N_SAMPLES);
        $display("Mismatches      : %0d", err_count);
        if (recv_idx == N_SAMPLES && err_count == 0)
            $display("RESULT: PASS (Bit-exact match with Python!)");
        else
            $display("RESULT: FAIL (Check waveform/mismatches)");
        $display("=============================================");
        $finish;
    end

    // Self-checking output monitor
    always @(posedge clk) begin
        if (!rst && m_axis_tvalid && m_axis_tready) begin
            if (recv_idx < N_SAMPLES) begin
                if (m_axis_tdata !== exp_m1_mem[recv_idx]) begin
                    if (err_count < 10) begin
                        $display("MISMATCH @ sample %0d: DUT=%0d (0x%04h), EXP=%0d (0x%04h)",
                                 recv_idx, m_axis_tdata, m_axis_tdata,
                                 exp_m1_mem[recv_idx], exp_m1_mem[recv_idx]);
                    end
                    err_count = err_count + 1;
                end
                recv_idx = recv_idx + 1;
            end
        end
    end

endmodule