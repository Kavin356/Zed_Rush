`timescale 1ns / 1ps

module ecg_ip_axi_wrapper (
    // Global Clock and Active-Low Reset (connect to FCLK_CLK0 / peripheral_aresetn)
    input  wire        aclk,
    input  wire        aresetn,

    // -------------------------------------------------------------------------
    // AXI4-Lite Slave Interface (Control & Status Registers)
    // -------------------------------------------------------------------------
    input  wire [4:0]  s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output reg         s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output reg         s_axi_wready,
    output reg  [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,

    input  wire [4:0]  s_axi_araddr,
    input  wire        s_axi_arvalid,
    output reg         s_axi_arready,
    output reg  [31:0] s_axi_rdata,
    output reg  [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready,

    // -------------------------------------------------------------------------
    // AXI4-Stream Slave (from AXI-DMA MM2S)
    // -------------------------------------------------------------------------
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    input  wire        s_axis_tlast,
    output wire        s_axis_tready,

    // -------------------------------------------------------------------------
    // AXI4-Stream Master (to AXI-DMA S2MM)
    // -------------------------------------------------------------------------
    output wire [31:0] m_axis_tdata,
    output wire        m_axis_tvalid,
    output wire        m_axis_tlast,
    input  wire        m_axis_tready
);

    // Control Register & Internal Reset
    reg  soft_rst;
    wire core_rst = (~aresetn) | soft_rst;

    // Core Telemetry Wires
    wire        r_peak_pulse;
    wire [31:0] peak_sample_idx;
    wire [31:0] peak_count;
    wire [31:0] rr_interval;
    wire [9:0]  bpm;
    wire [1:0]  class_id;
    wire        class_valid;
    wire [31:0] cycle_count;

    // Sticky status flags cleared by core_rst
    reg class_valid_latched;
    reg peak_seen_latched;

    always @(posedge aclk) begin
        if (core_rst) begin
            class_valid_latched <= 1'b0;
            peak_seen_latched   <= 1'b0;
        end else begin
            if (class_valid)
                class_valid_latched <= 1'b1;
            if (r_peak_pulse)
                peak_seen_latched <= 1'b1;
        end
    end

    // -------------------------------------------------------------------------
    // Instantiate Top-Level 5-Module ECG Pipeline
    // -------------------------------------------------------------------------
    ecg_soc_top u_ecg_soc_top (
        .clk             (aclk),
        .rst             (core_rst),
        .s_axis_tdata    (s_axis_tdata),
        .s_axis_tvalid   (s_axis_tvalid),
        .s_axis_tlast    (s_axis_tlast),
        .s_axis_tready   (s_axis_tready),
        .m_axis_tdata    (m_axis_tdata),
        .m_axis_tvalid   (m_axis_tvalid),
        .m_axis_tlast    (m_axis_tlast),
        .m_axis_tready   (m_axis_tready),
        .r_peak_pulse    (r_peak_pulse),
        .peak_sample_idx (peak_sample_idx),
        .peak_count      (peak_count),
        .rr_interval     (rr_interval),
        .bpm             (bpm),
        .class_id        (class_id),
        .class_valid     (class_valid),
        .cycle_count     (cycle_count)
    );

    // -------------------------------------------------------------------------
    // AXI4-Lite Write Channel (only offset 0x00 CONTROL is writable)
    // -------------------------------------------------------------------------
    always @(posedge aclk) begin
        if (!aresetn) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            s_axi_bresp   <= 2'b00;
            soft_rst      <= 1'b0;
        end else begin
            // Accept address and data together when no write response is pending
            if (!s_axi_awready && s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid) begin
                s_axi_awready <= 1'b1;
                s_axi_wready  <= 1'b1;
                if (s_axi_awaddr[4:2] == 3'b000 && s_axi_wstrb[0]) begin
                    soft_rst <= s_axi_wdata[0];
                end
            end else begin
                s_axi_awready <= 1'b0;
                s_axi_wready  <= 1'b0;
            end

            // Write response handshake
            if (s_axi_awready && s_axi_wready && !s_axi_bvalid) begin
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00; // OKAY
            end else if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // -------------------------------------------------------------------------
    // AXI4-Lite Read Channel
    // -------------------------------------------------------------------------
    always @(posedge aclk) begin
        if (!aresetn) begin
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rresp   <= 2'b00;
            s_axi_rdata   <= 32'd0;
        end else begin
            if (!s_axi_arready && s_axi_arvalid && !s_axi_rvalid) begin
                s_axi_arready <= 1'b1;
                s_axi_rvalid  <= 1'b1;
                s_axi_rresp   <= 2'b00; // OKAY
                case (s_axi_araddr[4:2])
                    3'd0: s_axi_rdata <= {31'd0, soft_rst};
                    3'd1: s_axi_rdata <= {30'd0, peak_seen_latched, class_valid_latched};
                    3'd2: s_axi_rdata <= {22'd0, bpm};
                    3'd3: s_axi_rdata <= {30'd0, class_id};
                    3'd4: s_axi_rdata <= peak_count;
                    3'd5: s_axi_rdata <= peak_sample_idx;
                    3'd6: s_axi_rdata <= rr_interval;
                    3'd7: s_axi_rdata <= cycle_count;
                    default: s_axi_rdata <= 32'd0;
                endcase
            end else begin
                s_axi_arready <= 1'b0;
                if (s_axi_rvalid && s_axi_rready)
                    s_axi_rvalid <= 1'b0;
            end
        end
    end

endmodule