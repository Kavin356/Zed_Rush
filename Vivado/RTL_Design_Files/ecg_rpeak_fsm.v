`timescale 1ns / 1ps

module ecg_rpeak_fsm #(
    parameter integer INIT_LEN       = 360,  // 1 second @ 360 Hz
    parameter integer REFRACTORY_LEN = 72    // 200 ms blanking @ 360 Hz
) (
    input  wire        clk,
    input  wire        rst,                  // Synchronous active-high reset

    // AXI4-Stream Slave (from Module 3: unsigned 32-bit MWI energy)
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,

    // Detection Outputs
    output reg         r_peak_pulse,         // 1-clock pulse when R-peak detected
    output reg  [31:0] peak_sample_idx,      // Sample index of detected R-peak
    output reg  [31:0] peak_count,           // Total R-peaks detected

    // Adaptive Threshold Debug/Status Registers
    output reg  [31:0] spki,
    output reg  [31:0] npki,
    output reg  [31:0] thresh_i1,
    output reg  [31:0] thresh_i2
);

    // Always ready to accept 1 sample per clock cycle
    assign s_axis_tready = 1'b1;

    // FSM States
    localparam ST_INIT   = 1'b0;
    localparam ST_DETECT = 1'b1;

    reg        state;
    reg [31:0] sample_idx;
    reg [31:0] init_max;
    reg [31:0] prev_val;
    reg [31:0] prev2_val;
    reg [31:0] refractory_cnt;

    // Pipeline flag: update thresh_i1/thresh_i2 one cycle AFTER spki/npki register
    reg        thresh_upd_pend;

    // Combinational next-state helpers for ST_INIT and ST_DETECT
    wire [31:0] init_max_next = (s_axis_tdata > init_max) ? s_axis_tdata : init_max;
    wire        is_local_peak = (prev_val > prev2_val) && (prev_val >= s_axis_tdata);
    wire [31:0] thresh_calc   = npki + ((spki - npki) >> 2);

    always @(posedge clk) begin
        if (rst) begin
            state           <= ST_INIT;
            sample_idx      <= 32'd0;
            init_max        <= 32'd0;
            prev_val        <= 32'd0;
            prev2_val       <= 32'd0;
            refractory_cnt  <= 32'd0;
            r_peak_pulse    <= 1'b0;
            peak_sample_idx <= 32'd0;
            peak_count      <= 32'd0;
            spki            <= 32'd0;
            npki            <= 32'd0;
            thresh_i1       <= 32'd0;
            thresh_i2       <= 32'd0;
            thresh_upd_pend <= 1'b0;
        end else begin
            // Default: 1-cycle pulse output
            r_peak_pulse <= 1'b0;

            // -----------------------------------------------------------------
            // Stage 2 (Pipelined Threshold Update): uses REGISTERED spki / npki
            // -----------------------------------------------------------------
            if (thresh_upd_pend) begin
                thresh_i1       <= thresh_calc;
                thresh_i2       <= thresh_calc >> 1;
                thresh_upd_pend <= 1'b0;
            end

            // -----------------------------------------------------------------
            // Stage 1 (Sample Processing & spki/npki Registration)
            // -----------------------------------------------------------------
            if (s_axis_tvalid && s_axis_tready) begin
                // Update 3-sample sliding window and sample counter
                prev2_val  <= prev_val;
                prev_val   <= s_axis_tdata;
                sample_idx <= sample_idx + 32'd1;

                case (state)
                    ST_INIT: begin
                        init_max <= init_max_next;

                        if (sample_idx == (INIT_LEN - 1)) begin
                            spki            <= init_max_next;
                            npki            <= init_max_next >> 3;
                            thresh_upd_pend <= 1'b1;
                            state           <= ST_DETECT;
                        end
                    end

                    ST_DETECT: begin
                        if (refractory_cnt != 32'd0) begin
                            refractory_cnt <= refractory_cnt - 32'd1;
                        end else if (is_local_peak) begin
                            if (prev_val > thresh_i1) begin
                                // Signal peak (R-peak detected)
                                r_peak_pulse    <= 1'b1;
                                peak_sample_idx <= sample_idx - 32'd1;
                                peak_count      <= peak_count + 32'd1;
                                refractory_cnt  <= REFRACTORY_LEN;
                                spki            <= (prev_val >> 3) + spki - (spki >> 3);
                                thresh_upd_pend <= 1'b1;
                            end else begin
                                // Noise peak
                                npki            <= (prev_val >> 3) + npki - (npki >> 3);
                                thresh_upd_pend <= 1'b1;
                            end
                        end
                    end

                    default: begin
                        state <= ST_INIT;
                    end
                endcase
            end
        end
    end

endmodule