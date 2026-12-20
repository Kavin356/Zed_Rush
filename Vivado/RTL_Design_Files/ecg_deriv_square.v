`timescale 1ns / 1ps

module ecg_deriv_square (
    input  wire               clk,
    input  wire               rst,            // Synchronous active-high reset

    // AXI4-Stream Slave (from Module 1: Bandpass Filter)
    input  wire signed [15:0] s_axis_tdata,
    input  wire               s_axis_tvalid,
    output wire               s_axis_tready,

    // AXI4-Stream Master (to Module 3: Moving-Window Integrator)
    output reg         [31:0] m_axis_tdata,
    output reg                m_axis_tvalid,
    input  wire               m_axis_tready
);

    // Backpressure handling: accept when output register is free or downstream accepts
    assign s_axis_tready = (~m_axis_tvalid) || m_axis_tready;
    wire accept_in = s_axis_tvalid && s_axis_tready;

    // 4-sample delay line for x[n-1] .. x[n-4]
    reg signed [15:0] x_d [0:3];

    // Combinational derivative and squaring (blocking assignments, no latches)
    reg signed [18:0] deriv_wide;
    reg signed [15:0] deriv_scaled;

    (* use_dsp = "yes" *)
    reg signed [31:0] sq_prod;

    always @(*) begin
        // d[n] = 2*x[n] + x[n-1] - x[n-3] - 2*x[n-4]
        deriv_wide   = ({ {2{s_axis_tdata[15]}}, s_axis_tdata, 1'b0 })
                     + ({ {3{x_d[0][15]}}, x_d[0] })
                     - ({ {3{x_d[2][15]}}, x_d[2] })
                     - ({ {2{x_d[3][15]}}, x_d[3], 1'b0 });

        // Arithmetic right shift by 3 (divide by 8)
        deriv_scaled = deriv_wide[18:3];

        // DSP48E1 squaring (result is always non-negative)
        sq_prod      = deriv_scaled * deriv_scaled;
    end

    integer i;

    // Sequential updates (non-blocking assignments, synchronous reset)
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 4; i = i + 1)
                x_d[i] <= 16'sd0;
            m_axis_tdata  <= 32'd0;
            m_axis_tvalid <= 1'b0;
        end else begin
            if (accept_in) begin
                x_d[0] <= s_axis_tdata;
                for (i = 1; i < 4; i = i + 1)
                    x_d[i] <= x_d[i - 1];

                m_axis_tdata  <= sq_prod;
                m_axis_tvalid <= 1'b1;
            end else if (m_axis_tready) begin
                m_axis_tvalid <= 1'b0;
            end
        end
    end

endmodule