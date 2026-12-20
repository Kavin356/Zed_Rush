`timescale 1ns / 1ps

module ecg_bandpass_filter (
    input  wire               clk,
    input  wire               rst,            // Synchronous active-high reset

    // AXI4-Stream Slave (from AXI-DMA MM2S)
    input  wire signed [15:0] s_axis_tdata,
    input  wire               s_axis_tvalid,
    input  wire               s_axis_tlast,
    output wire               s_axis_tready,

    // AXI4-Stream Master (to Module 2 / output stream)
    output reg  signed [15:0] m_axis_tdata,
    output reg                m_axis_tvalid,
    output reg                m_axis_tlast,
    input  wire               m_axis_tready
);

    // -------------------------------------------------------------------------
    // Stage 1 <-> Stage 2 Pipeline Handshake
    // -------------------------------------------------------------------------
    reg                s1_valid_r;
    reg                s1_last_r;
    reg  signed [23:0] s2_reg;

    wire s2_ready = (~m_axis_tvalid) || m_axis_tready;
    wire accept_s2 = s1_valid_r && s2_ready;

    assign s_axis_tready = (~s1_valid_r) || s2_ready;
    wire accept_in = s_axis_tvalid && s_axis_tready;

    // -------------------------------------------------------------------------
    // Delay Lines & Running Sums (Integer Pan-Tompkins LP + HP, 0 DSP48E1)
    // -------------------------------------------------------------------------
    // Stage 1 (Low-Pass) state
    reg signed [15:0] x_d  [0:5];     // 6-sample input delay line
    reg signed [19:0] s1_d [0:5];     // 6-sample stage-1 LP delay line
    reg signed [19:0] s1;             // Stage-1 LP running sum (DC gain = 6)
    reg signed [23:0] s2;             // Stage-2 LP running sum (DC gain = 36)

    // Stage 2 (High-Pass) state
    reg signed [23:0] lp_d [0:31];    // 32-sample HP delay line
    reg signed [29:0] lp_sum;         // HP 32-sample running sum

    // Stage 1 combinational math
    reg signed [19:0] s1_next;
    reg signed [23:0] s2_next;

    always @(*) begin
        s1_next = s1 + {{4{s_axis_tdata[15]}}, s_axis_tdata} - {{4{x_d[5][15]}}, x_d[5]};
        s2_next = s2 + {{4{s1_next[19]}}, s1_next} - {{4{s1_d[5][19]}}, s1_d[5]};
    end

    // Stage 2 combinational math (starts cleanly from registered s2_reg)
    reg signed [29:0] lp_sum_next;
    reg signed [30:0] hp_wide;
    reg signed [25:0] hp_shifted;
    reg signed [15:0] hp_sat;

    always @(*) begin
        lp_sum_next = lp_sum + {{6{s2_reg[23]}}, s2_reg} - {{6{lp_d[31][23]}}, lp_d[31]};
        hp_wide     = ({{2{lp_d[15][23]}}, lp_d[15], 5'b00000}) - {lp_sum_next[29], lp_sum_next};
        hp_shifted  = hp_wide[30:5];

        if (hp_shifted > 26'sd32767)
            hp_sat = 16'sd32767;
        else if (hp_shifted < -26'sd32768)
            hp_sat = -16'sd32768;
        else
            hp_sat = hp_shifted[15:0];
    end

    integer i;

    // -------------------------------------------------------------------------
    // Sequential Pipeline Registers
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            s1            <= 20'sd0;
            s2            <= 24'sd0;
            s2_reg        <= 24'sd0;
            s1_valid_r    <= 1'b0;
            s1_last_r     <= 1'b0;
            lp_sum        <= 30'sd0;
            for (i = 0; i < 6; i = i + 1) begin
                x_d[i]  <= 16'sd0;
                s1_d[i] <= 20'sd0;
            end
            for (i = 0; i < 32; i = i + 1) begin
                lp_d[i] <= 24'sd0;
            end
            m_axis_tdata  <= 16'sd0;
            m_axis_tvalid <= 1'b0;
            m_axis_tlast  <= 1'b0;
        end else begin
            // Stage 1: Low-Pass Filter (s1 + s2)
            if (accept_in) begin
                x_d[0] <= s_axis_tdata;
                for (i = 1; i < 6; i = i + 1)
                    x_d[i] <= x_d[i - 1];

                s1_d[0] <= s1_next;
                for (i = 1; i < 6; i = i + 1)
                    s1_d[i] <= s1_d[i - 1];

                s1         <= s1_next;
                s2         <= s2_next;
                s2_reg     <= s2_next;
                s1_valid_r <= 1'b1;
                s1_last_r  <= s_axis_tlast;
            end else if (s2_ready) begin
                s1_valid_r <= 1'b0;
                s1_last_r  <= 1'b0;
            end

            // Stage 2: High-Pass Filter + 16-bit Saturation
            if (accept_s2) begin
                lp_d[0] <= s2_reg;
                for (i = 1; i < 32; i = i + 1)
                    lp_d[i] <= lp_d[i - 1];

                lp_sum        <= lp_sum_next;
                m_axis_tdata  <= hp_sat;
                m_axis_tvalid <= 1'b1;
                m_axis_tlast  <= s1_last_r;
            end else if (m_axis_tready) begin
                m_axis_tvalid <= 1'b0;
                m_axis_tlast  <= 1'b0;
            end
        end
    end

endmodule