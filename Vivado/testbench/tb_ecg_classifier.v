`timescale 1ns / 1ps

module tb_ecg_classifier;

    localparam integer N_PEAKS    = 12;   // Matches Module 4 output
    localparam integer N_BEATS    = 11;   // N_PEAKS - 1 intervals
    localparam integer CLK_PERIOD = 10;   // 100 MHz

    reg         clk;
    reg         rst;
    reg         r_peak_pulse;
    reg  [31:0] peak_sample_idx;

    wire [31:0] rr_interval;
    wire [9:0]  bpm;
    wire [1:0]  class_id;
    wire        class_valid;

    reg [31:0] peak_mem [0:N_PEAKS-1];
    reg [31:0] exp_mem  [0:N_BEATS-1];

    integer p_idx;
    integer b_idx;
    integer err_count;

    ecg_classifier uut (
        .clk             (clk),
        .rst             (rst),
        .r_peak_pulse    (r_peak_pulse),
        .peak_sample_idx (peak_sample_idx),
        .rr_interval     (rr_interval),
        .bpm             (bpm),
        .class_id        (class_id),
        .class_valid     (class_valid)
    );

    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    initial begin
        $readmemh("E:/ECG_Cardiac_Arrhythmia_Diagnostic_SoC/vectors/expected_m4_peaks.hex", peak_mem);
        $readmemh("E:/ECG_Cardiac_Arrhythmia_Diagnostic_SoC/vectors/expected_m5.hex", exp_mem);
    end

    initial begin
        rst             = 1'b1;
        r_peak_pulse    = 1'b0;
        peak_sample_idx = 32'd0;
        b_idx           = 0;
        err_count       = 0;

        repeat (5) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        // Send each peak spaced by 25 clock cycles so the 15-cycle divider completes
        for (p_idx = 0; p_idx < N_PEAKS; p_idx = p_idx + 1) begin
            @(negedge clk);
            r_peak_pulse    = 1'b1;
            peak_sample_idx = peak_mem[p_idx];
            @(negedge clk);
            r_peak_pulse    = 1'b0;
            repeat (25) @(posedge clk);
        end

        repeat (10) @(posedge clk);

        $display("=============================================");
        $display("Module 5 Self-Checking Testbench Complete");
        $display("Beats Checked   : %0d / %0d", b_idx, N_BEATS);
        $display("Mismatches      : %0d", err_count);
        if (b_idx == N_BEATS && err_count == 0)
            $display("RESULT: PASS (Bit-exact match with Python!)");
        else
            $display("RESULT: FAIL");
        $display("=============================================");
        $finish;
    end

    reg [15:0] exp_rr;
    reg [9:0]  exp_bpm;
    reg [1:0]  exp_cls;

    always @(posedge clk) begin
        if (!rst && class_valid) begin
            exp_rr  = exp_mem[b_idx][31:16];
            exp_bpm = exp_mem[b_idx][13:4];
            exp_cls = exp_mem[b_idx][1:0];

            $display("BEAT #%0d: RR=%0d (EXP:%0d)  BPM=%0d (EXP:%0d)  CLS=%0d (EXP:%0d)",
                     b_idx + 1, rr_interval, exp_rr, bpm, exp_bpm, class_id, exp_cls);

            if (rr_interval !== {16'd0, exp_rr} || bpm !== exp_bpm || class_id !== exp_cls)
                err_count = err_count + 1;

            b_idx = b_idx + 1;
        end
    end

endmodule