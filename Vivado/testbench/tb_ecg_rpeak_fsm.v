`timescale 1ns / 1ps

module tb_ecg_rpeak_fsm;

    localparam integer N_SAMPLES   = 3600;
    localparam integer N_EXP_PEAKS = 12;   // <-- UPDATE to match gen_m4_vectors.py output
    localparam integer CLK_PERIOD  = 10;   // 100 MHz

    reg         clk;
    reg         rst;
    reg  [31:0] s_axis_tdata;
    reg         s_axis_tvalid;
    wire        s_axis_tready;

    wire        r_peak_pulse;
    wire [31:0] peak_sample_idx;
    wire [31:0] peak_count;
    wire [31:0] spki;
    wire [31:0] npki;
    wire [31:0] thresh_i1;
    wire [31:0] thresh_i2;

    reg [31:0] in_mem       [0:N_SAMPLES-1];
    reg [31:0] exp_peak_mem [0:63];        // Holds up to 64 expected peaks

    integer send_idx;
    integer det_idx;
    integer err_count;

    ecg_rpeak_fsm #(
        .INIT_LEN       (360),
        .REFRACTORY_LEN (72)
    ) uut (
        .clk             (clk),
        .rst             (rst),
        .s_axis_tdata    (s_axis_tdata),
        .s_axis_tvalid   (s_axis_tvalid),
        .s_axis_tready   (s_axis_tready),
        .r_peak_pulse    (r_peak_pulse),
        .peak_sample_idx (peak_sample_idx),
        .peak_count      (peak_count),
        .spki            (spki),
        .npki            (npki),
        .thresh_i1       (thresh_i1),
        .thresh_i2       (thresh_i2)
    );

    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    initial begin
        $readmemh("E:/ECG_Cardiac_Arrhythmia_Diagnostic_SoC/vectors/expected_m3.hex", in_mem);
        $readmemh("E:/ECG_Cardiac_Arrhythmia_Diagnostic_SoC/vectors/expected_m4_peaks.hex", exp_peak_mem);
    end

    initial begin
        rst           = 1'b1;
        s_axis_tdata  = 32'd0;
        s_axis_tvalid = 1'b0;
        send_idx      = 0;
        det_idx       = 0;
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
        s_axis_tdata  = 32'd0;

        repeat (10) @(posedge clk);

        $display("=============================================");
        $display("Module 4 Self-Checking Testbench Complete");
        $display("Peaks Detected  : %0d (Expected: %0d)", det_idx, N_EXP_PEAKS);
        $display("Mismatches      : %0d", err_count);
        $display("Final SPKI=%0d  NPKI=%0d  THRESH_I1=%0d", spki, npki, thresh_i1);
        if (det_idx == N_EXP_PEAKS && err_count == 0)
            $display("RESULT: PASS (Bit-exact match with Python!)");
        else
            $display("RESULT: CHECK N_EXP_PEAKS or mismatches");
        $display("=============================================");
        $finish;
    end

    always @(posedge clk) begin
        if (!rst && r_peak_pulse) begin
            $display("R-PEAK #%0d @ sample %0d (EXP: %0d)",
                     det_idx, peak_sample_idx, exp_peak_mem[det_idx]);
            if (peak_sample_idx !== exp_peak_mem[det_idx])
                err_count = err_count + 1;
            det_idx = det_idx + 1;
        end
    end

endmodule