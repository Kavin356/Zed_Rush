`timescale 1ns / 1ps

module ecg_mwi #(
    parameter integer WIN_LEN = 54            // ~150 ms at 360 Hz
) (
    input  wire        clk,
    input  wire        rst,                   // Synchronous active-high reset

    // AXI4-Stream Slave (from Module 2: Derivative + Squaring)
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,

    // AXI4-Stream Master (to Module 4: Adaptive Dual-Threshold FSM)
    output reg  [31:0] m_axis_tdata,
    output reg         m_axis_tvalid,
    input  wire        m_axis_tready
);

    // Backpressure handling: accept when output register is free or downstream accepts
    assign s_axis_tready = (~m_axis_tvalid) || m_axis_tready;
    wire accept_in = s_axis_tvalid && s_axis_tready;

    // 54-sample delay line (unsigned 32-bit samples)
    reg [31:0] delay_line [0:WIN_LEN-1];

    // 38-bit running sum (32 + 6 bits headroom for WIN_LEN <= 64)
    reg [37:0] win_sum;

    // Combinational next-sum and scaled output (blocking assignments, no latches)
    reg [37:0] win_sum_next;
    reg [31:0] mwi_out_next;

    always @(*) begin
        win_sum_next = win_sum
                     + {6'd0, s_axis_tdata}
                     - {6'd0, delay_line[WIN_LEN-1]};

        // Divide by 64 using right shift (unsigned 32-bit result)
        mwi_out_next = win_sum_next[37:6];
    end

    integer i;

    // Sequential updates (non-blocking assignments, synchronous reset)
    always @(posedge clk) begin
        if (rst) begin
            win_sum <= 38'd0;
            for (i = 0; i < WIN_LEN; i = i + 1)
                delay_line[i] <= 32'd0;
            m_axis_tdata  <= 32'd0;
            m_axis_tvalid <= 1'b0;
        end else begin
            if (accept_in) begin
                delay_line[0] <= s_axis_tdata;
                for (i = 1; i < WIN_LEN; i = i + 1)
                    delay_line[i] <= delay_line[i - 1];

                win_sum       <= win_sum_next;
                m_axis_tdata  <= mwi_out_next;
                m_axis_tvalid <= 1'b1;
            end else if (m_axis_tready) begin
                m_axis_tvalid <= 1'b0;
            end
        end
    end

endmodule