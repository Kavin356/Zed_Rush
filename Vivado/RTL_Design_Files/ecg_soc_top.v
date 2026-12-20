`timescale 1ns / 1ps

module ecg_soc_top (
    input  wire        clk,
    input  wire        rst,               // Synchronous active-high reset

    // AXI4-Stream Slave (from AXI-DMA MM2S: signed 16-bit ECG sample in [15:0])
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    input  wire        s_axis_tlast,
    output wire        s_axis_tready,

    // AXI4-Stream Master (to AXI-DMA S2MM: {15'd0, r_peak_pulse, filtered_ecg[15:0]})
    output wire [31:0] m_axis_tdata,
    output wire        m_axis_tvalid,
    output wire        m_axis_tlast,
    input  wire        m_axis_tready,

    // Status & Telemetry Outputs (for AXI4-Lite registers / LEDs / live demo)
    output wire        r_peak_pulse,
    output wire [31:0] peak_sample_idx,
    output wire [31:0] peak_count,
    output wire [31:0] rr_interval,
    output wire [9:0]  bpm,
    output wire [1:0]  class_id,
    output wire        class_valid,
    output reg  [31:0] cycle_count        // Active PL processing cycles
);

    // -------------------------------------------------------------------------
    // Internal Interconnect Wires
    // -------------------------------------------------------------------------
    // M1 -> M2
    wire signed [15:0] m1_tdata;
    wire               m1_tvalid;
    wire               m1_tready;

    // M2 -> M3
    wire [31:0]        m2_tdata;
    wire               m2_tvalid;
    wire               m2_tready;

    // M3 -> M4
    wire [31:0]        m3_tdata;
    wire               m3_tvalid;
    wire               m3_tready;

    // -------------------------------------------------------------------------
    // Active Cycle Counter (for PL vs. ARM speedup benchmarking)
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst)
            cycle_count <= 32'd0;
        else if (s_axis_tvalid && s_axis_tready)
            cycle_count <= cycle_count + 32'd1;
    end

    // -------------------------------------------------------------------------
    // M1: Cascaded Integer LP + HP Bandpass Filter (5-15 Hz)
    // -------------------------------------------------------------------------
    ecg_bandpass_filter u_m1_bandpass (
        .clk           (clk),
        .rst           (rst),
        .s_axis_tdata  (s_axis_tdata[15:0]),
        .s_axis_tvalid (s_axis_tvalid),
        .s_axis_tlast  (s_axis_tlast),
        .s_axis_tready (s_axis_tready),
        .m_axis_tdata  (m1_tdata),
        .m_axis_tvalid (m1_tvalid),
        .m_axis_tlast  (m_axis_tlast),
        .m_axis_tready (m1_tready)
    );

    // Pack filtered ECG sample + R-peak flag for optional live streaming out
    assign m_axis_tdata  = {15'd0, r_peak_pulse, m1_tdata};
    assign m_axis_tvalid = m1_tvalid;

    // -------------------------------------------------------------------------
    // M2: 5-Point Derivative + DSP48E1 Squaring Unit
    // -------------------------------------------------------------------------
    ecg_deriv_square u_m2_deriv_sq (
        .clk           (clk),
        .rst           (rst),
        .s_axis_tdata  (m1_tdata),
        .s_axis_tvalid (m1_tvalid),
        .s_axis_tready (m1_tready),
        .m_axis_tdata  (m2_tdata),
        .m_axis_tvalid (m2_tvalid),
        .m_axis_tready (m2_tready)
    );

    // -------------------------------------------------------------------------
    // M3: Moving-Window Integrator (54 samples @ 360 Hz)
    // -------------------------------------------------------------------------
    ecg_mwi #(
        .WIN_LEN(54)
    ) u_m3_mwi (
        .clk           (clk),
        .rst           (rst),
        .s_axis_tdata  (m2_tdata),
        .s_axis_tvalid (m2_tvalid),
        .s_axis_tready (m2_tready),
        .m_axis_tdata  (m3_tdata),
        .m_axis_tvalid (m3_tvalid),
        .m_axis_tready (m3_tready)
    );

    // -------------------------------------------------------------------------
    // M4: Adaptive Dual-Threshold R-Peak Detector FSM
    // -------------------------------------------------------------------------
    ecg_rpeak_fsm #(
        .INIT_LEN       (360),
        .REFRACTORY_LEN (72)
    ) u_m4_rpeak_fsm (
        .clk             (clk),
        .rst             (rst),
        .s_axis_tdata    (m3_tdata),
        .s_axis_tvalid   (m3_tvalid),
        .s_axis_tready   (m3_tready),
        .r_peak_pulse    (r_peak_pulse),
        .peak_sample_idx (peak_sample_idx),
        .peak_count      (peak_count),
        .spki            (),
        .npki            (),
        .thresh_i1       (),
        .thresh_i2       ()
    );

    // -------------------------------------------------------------------------
    // M5: R-R Interval & Arrhythmia Classifier
    // -------------------------------------------------------------------------
    ecg_classifier u_m5_classifier (
        .clk             (clk),
        .rst             (rst),
        .r_peak_pulse    (r_peak_pulse),
        .peak_sample_idx (peak_sample_idx),
        .rr_interval     (rr_interval),
        .bpm             (bpm),
        .class_id        (class_id),
        .class_valid     (class_valid)
    );

endmodule