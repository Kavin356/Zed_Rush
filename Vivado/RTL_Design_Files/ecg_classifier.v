`timescale 1ns / 1ps

module ecg_classifier (
    input  wire        clk,
    input  wire        rst,               // Synchronous active-high reset

    // Inputs from Module 4 (ecg_rpeak_fsm)
    input  wire        r_peak_pulse,      // 1-clock pulse on each detected R-peak
    input  wire [31:0] peak_sample_idx,   // Sample index of detected R-peak

    // Outputs (to AXI4-Lite Status Registers / Live Demo)
    output reg  [31:0] rr_interval,       // Samples between last two R-peaks
    output reg  [9:0]  bpm,               // Instantaneous heart rate (BPM)
    output reg  [1:0]  class_id,          // 00=Normal, 01=Brady, 10=Tachy, 11=PVC
    output reg         class_valid        // 1-clock pulse when BPM & class_id update
);

    localparam [1:0] CLS_NORMAL = 2'b00;
    localparam [1:0] CLS_BRADY  = 2'b01;
    localparam [1:0] CLS_TACHY  = 2'b10;
    localparam [1:0] CLS_PVC    = 2'b11;

    reg        has_prev_peak;
    reg        has_avg_rr;
    reg [31:0] prev_peak_idx;
    reg [31:0] avg_rr;

    // 15-bit restoring divider registers for exact integer 21600 / rr_interval
    reg        div_busy;
    reg [4:0]  div_cnt;
    reg [14:0] div_num;
    reg [31:0] div_den;
    reg [31:0] div_rem;
    reg [14:0] div_quot;

    // Combinational helpers (blocking assignments, no latches)
    reg [31:0] rr_next;
    reg signed [32:0] rr_diff;
    reg [31:0] avg_rr_next;
    reg [34:0] rr_x5;
    reg [34:0] avg_x4;
    reg [1:0]  cls_next;

    reg [31:0] rem_shifted;
    reg [31:0] rem_next;
    reg [14:0] quot_next;

    always @(*) begin
        // Default values to prevent inferred latches
        rr_next     = 32'd0;
        rr_diff     = 33'sd0;
        avg_rr_next = avg_rr;
        rr_x5       = 35'd0;
        avg_x4      = 35'd0;
        cls_next    = class_id;

        if (r_peak_pulse && has_prev_peak && (peak_sample_idx > prev_peak_idx)) begin
            rr_next = peak_sample_idx - prev_peak_idx;

            if (!has_avg_rr) begin
                avg_rr_next = rr_next;
            end else begin
                rr_diff     = $signed({1'b0, rr_next}) - $signed({1'b0, avg_rr});
                avg_rr_next = $signed({1'b0, avg_rr}) + (rr_diff >>> 2);
            end

            // Compare 5 * rr_next < 4 * avg_rr (i.e., rr_next < 0.8 * avg_rr)
            rr_x5  = ({1'b0, rr_next, 2'b00}) + ({3'b000, rr_next});
            avg_x4 = ({1'b0, avg_rr,  2'b00});

            if (has_avg_rr && (rr_x5 < avg_x4))
                cls_next = CLS_PVC;
            else if (rr_next > 32'd360)
                cls_next = CLS_BRADY;
            else if (rr_next < 32'd216)
                cls_next = CLS_TACHY;
            else
                cls_next = CLS_NORMAL;
        end

        // Restoring divider step
        rem_shifted = {div_rem[30:0], div_num[14]};
        if (rem_shifted >= div_den) begin
            rem_next  = rem_shifted - div_den;
            quot_next = {div_quot[13:0], 1'b1};
        end else begin
            rem_next  = rem_shifted;
            quot_next = {div_quot[13:0], 1'b0};
        end
    end

    // Sequential logic (non-blocking assignments, synchronous reset)
    always @(posedge clk) begin
        if (rst) begin
            has_prev_peak <= 1'b0;
            has_avg_rr    <= 1'b0;
            prev_peak_idx <= 32'd0;
            avg_rr        <= 32'd0;
            rr_interval   <= 32'd0;
            bpm           <= 10'd0;
            class_id      <= CLS_NORMAL;
            class_valid   <= 1'b0;

            div_busy      <= 1'b0;
            div_cnt       <= 5'd0;
            div_num       <= 15'd0;
            div_den       <= 32'd1;
            div_rem       <= 32'd0;
            div_quot      <= 15'd0;
        end else begin
            class_valid <= 1'b0;

            // Advance divider if busy
            if (div_busy) begin
                div_num  <= {div_num[13:0], 1'b0};
                div_rem  <= rem_next;
                div_quot <= quot_next;

                if (div_cnt == 5'd1) begin
                    div_busy    <= 1'b0;
                    div_cnt     <= 5'd0;
                    bpm         <= (quot_next > 15'd1023) ? 10'd1023 : quot_next[9:0];
                    class_valid <= 1'b1;
                end else begin
                    div_cnt <= div_cnt - 5'd1;
                end
            end

            // Capture incoming R-peak
            if (r_peak_pulse) begin
                prev_peak_idx <= peak_sample_idx;
                has_prev_peak <= 1'b1;

                if (has_prev_peak && (peak_sample_idx > prev_peak_idx)) begin
                    rr_interval <= rr_next;
                    avg_rr      <= avg_rr_next;
                    has_avg_rr  <= 1'b1;
                    class_id    <= cls_next;

                    // Start exact integer division: 21600 / rr_next
                    div_num  <= 15'd21600;
                    div_den  <= rr_next;
                    div_rem  <= 32'd0;
                    div_quot <= 15'd0;
                    div_cnt  <= 5'd15;
                    div_busy <= 1'b1;
                end
            end
        end
    end

endmodule