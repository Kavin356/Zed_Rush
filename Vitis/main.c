#include <stdio.h>
#include <stdint.h>
#include "xil_printf.h"
#include "xil_io.h"
#include "xil_cache.h"
#include "xuartps_hw.h"
#include "xparameters.h"
#include "sleep.h"
#include "ecg_multi_data.h"

/* Hardware Base Addresses */
#define ECG_IP_BASE     0x40000000U
#define AXI_DMA_BASE    0x40400000U

/* ecg_ip_axi_wrapper AXI4-Lite Register Offsets */
#define ECG_REG_CTRL    0x00U
#define ECG_REG_STATUS  0x04U
#define ECG_REG_BPM     0x08U
#define ECG_REG_CLASS   0x0CU
#define ECG_REG_PK_CNT  0x10U
#define ECG_REG_PK_IDX  0x14U
#define ECG_REG_RR      0x18U
#define ECG_REG_CYCLES  0x1CU

/* AXI-DMA Simple Mode Offsets */
#define DMA_MM2S_DMACR  0x00U
#define DMA_MM2S_DMASR  0x04U
#define DMA_MM2S_SA     0x18U
#define DMA_MM2S_LENGTH 0x28U
#define DMA_S2MM_DMACR  0x30U
#define DMA_S2MM_DMASR  0x34U
#define DMA_S2MM_DA     0x48U
#define DMA_S2MM_LENGTH 0x58U

/* ARM Cortex-A9 Global Timer (333.333 MHz) */
#define GTIMER_LO       0xF8F00200U
#define GTIMER_HI       0xF8F00204U
#define GTIMER_CTRL     0xF8F00208U
#define GT_TICKS_PER_US 333.333333

#define STREAM_STEP_US  2777

static int32_t  tx_buf[N_SAMPLES] __attribute__((aligned(32)));
static uint32_t rx_buf[N_SAMPLES] __attribute__((aligned(32)));

static inline uint64_t gt_read(void) {
    uint32_t hi1, lo, hi2;
    do {
        hi1 = Xil_In32(GTIMER_HI);
        lo  = Xil_In32(GTIMER_LO);
        hi2 = Xil_In32(GTIMER_HI);
    } while (hi1 != hi2);
    return (((uint64_t)hi1) << 32) | lo;
}

static int poll_uart_record_cmd(int current_rec) {
    while (XUartPs_IsReceiveData(STDIN_BASEADDRESS)) {
        char c = (char)XUartPs_RecvByte(STDIN_BASEADDRESS);
        if (c >= '0' && c <= '9') {
            int idx = c - '0';
            if (idx < NUM_RECORDS) return idx;
        } else if (c == 'n' || c == 'N') {
            return (current_rec + 1) % NUM_RECORDS;
        } else if (c == 'p' || c == 'P') {
            return (current_rec - 1 + NUM_RECORDS) % NUM_RECORDS;
        }
    }
    return current_rec;
}

static uint32_t classify_rr(uint32_t rr, uint32_t avg_rr) {
    if (avg_rr > 0U && ((rr << 2) + rr) < (avg_rr << 2)) {
        return 3U; /* PVC */
    } else if (rr > 360U) {
        return 1U; /* Bradycardia */
    } else if (rr < 216U) {
        return 2U; /* Tachycardia */
    }
    return 0U;     /* Normal */
}

static void run_pl_dma(int rec_idx, uint32_t *pl_cycles, uint32_t *pl_e2e_ticks,
                       uint32_t *bpm, uint32_t *cls, uint32_t *rr, uint32_t *peaks) {
    for (int i = 0; i < N_SAMPLES; i++) {
        tx_buf[i] = (int32_t)ECG_RECORDS[rec_idx][i];
    }

    Xil_Out32(ECG_IP_BASE + ECG_REG_CTRL, 1U);
    usleep(10);
    Xil_Out32(ECG_IP_BASE + ECG_REG_CTRL, 0U);

    Xil_Out32(AXI_DMA_BASE + DMA_MM2S_DMACR, 0x4U);
    Xil_Out32(AXI_DMA_BASE + DMA_S2MM_DMACR, 0x4U);
    while ((Xil_In32(AXI_DMA_BASE + DMA_MM2S_DMACR) & 0x4U) ||
           (Xil_In32(AXI_DMA_BASE + DMA_S2MM_DMACR) & 0x4U));

    Xil_DCacheFlushRange((UINTPTR)tx_buf, N_SAMPLES * sizeof(int32_t));
    Xil_DCacheFlushRange((UINTPTR)rx_buf, N_SAMPLES * sizeof(uint32_t));

    uint64_t t1 = gt_read();

    Xil_Out32(AXI_DMA_BASE + DMA_S2MM_DMACR, 0x1U);
    Xil_Out32(AXI_DMA_BASE + DMA_S2MM_DA, (UINTPTR)rx_buf);
    Xil_Out32(AXI_DMA_BASE + DMA_S2MM_LENGTH, N_SAMPLES * sizeof(uint32_t));

    Xil_Out32(AXI_DMA_BASE + DMA_MM2S_DMACR, 0x1U);
    Xil_Out32(AXI_DMA_BASE + DMA_MM2S_SA, (UINTPTR)tx_buf);
    Xil_Out32(AXI_DMA_BASE + DMA_MM2S_LENGTH, N_SAMPLES * sizeof(int32_t));

    while (!(Xil_In32(AXI_DMA_BASE + DMA_MM2S_DMASR) & 0x2U));
    while (!(Xil_In32(AXI_DMA_BASE + DMA_S2MM_DMASR) & 0x2U));

    uint64_t t2 = gt_read();
    Xil_DCacheInvalidateRange((UINTPTR)rx_buf, N_SAMPLES * sizeof(uint32_t));

    *pl_e2e_ticks = (uint32_t)(t2 - t1);
    *pl_cycles    = Xil_In32(ECG_IP_BASE + ECG_REG_CYCLES);
    *bpm          = Xil_In32(ECG_IP_BASE + ECG_REG_BPM);
    *cls          = Xil_In32(ECG_IP_BASE + ECG_REG_CLASS) & 0x3U;
    *rr           = Xil_In32(ECG_IP_BASE + ECG_REG_RR);
    *peaks        = Xil_In32(ECG_IP_BASE + ECG_REG_PK_CNT);
}

int main(void) {
    Xil_Out32(GTIMER_CTRL, 0x1U);

    int rec_idx = 0;
    const double ps_only_us = 6366.95;

    while (1) {
        uint32_t pl_cycles = 0, pl_e2e_ticks = 0;
        uint32_t bpm = 0, cls = 0, rr = 0, peaks = 0;

        run_pl_dma(rec_idx, &pl_cycles, &pl_e2e_ticks, &bpm, &cls, &rr, &peaks);

        /* Scan whole 10 s rx_buf to find worst/abnormal class in this record */
        uint32_t worst_cls = cls;
        uint32_t prev_idx_scan = 0;
        uint32_t avg_rr_scan = 0;
        int first_pk_scan = 1;
        for (int i = 0; i < N_SAMPLES; i++) {
            if ((rx_buf[i] >> 16) & 0x1U) {
                if (first_pk_scan) {
                    prev_idx_scan = (uint32_t)i;
                    first_pk_scan = 0;
                } else {
                    uint32_t cur_rr = (uint32_t)i - prev_idx_scan;
                    prev_idx_scan = (uint32_t)i;
                    if (cur_rr > 0U) {
                        uint32_t c = classify_rr(cur_rr, avg_rr_scan);
                        if (c == 3U || (worst_cls == 0U && c != 0U)) {
                            worst_cls = c;
                        }
                        if (avg_rr_scan == 0U) {
                            avg_rr_scan = cur_rr;
                        } else {
                            int32_t diff = (int32_t)cur_rr - (int32_t)avg_rr_scan;
                            avg_rr_scan = (uint32_t)((int32_t)avg_rr_scan + (diff >> 2));
                        }
                    }
                }
            }
        }

        double pl_comp_us = (double)pl_cycles / 100.0;
        double pl_e2e_us  = (double)pl_e2e_ticks / GT_TICKS_PER_US;
        double sp_e2e     = (pl_e2e_us > 0.0) ? (ps_only_us / pl_e2e_us) : 0.0;
        double sp_comp    = (pl_comp_us > 0.0) ? (ps_only_us / pl_comp_us) : 0.0;

        printf("META,%d,%s,%u,%u,%u,%u,%u,%.2f,%.2f,%.2f,%.2f\r\n",
               rec_idx, ECG_RECORD_LABELS[rec_idx],
               (unsigned)bpm, (unsigned)worst_cls, (unsigned)rr, (unsigned)peaks,
               (unsigned)pl_cycles, pl_e2e_us, ps_only_us, sp_e2e, sp_comp);

        /* Stream filtered ECG + live per-beat classification updates */
        uint32_t prev_idx = 0;
        uint32_t avg_rr = 0;
        int first_pk = 1;

        for (int i = 0; i < N_SAMPLES; i++) {
            int next_rec = poll_uart_record_cmd(rec_idx);
            if (next_rec != rec_idx) {
                rec_idx = next_rec;
                break;
            }

            int16_t bp_sample = (int16_t)(rx_buf[i] & 0xFFFFU);
            uint8_t pk_flag   = (uint8_t)((rx_buf[i] >> 16) & 0x1U);
            printf("S,%d,%d,%u\r\n", i, (int)bp_sample, (unsigned)pk_flag);

            if (pk_flag) {
                if (first_pk) {
                    prev_idx = (uint32_t)i;
                    first_pk = 0;
                } else {
                    uint32_t cur_rr = (uint32_t)i - prev_idx;
                    prev_idx = (uint32_t)i;
                    if (cur_rr > 0U) {
                        uint32_t cur_bpm = 21600U / cur_rr;
                        if (cur_bpm > 1023U) cur_bpm = 1023U;
                        uint32_t cur_cls = classify_rr(cur_rr, avg_rr);

                        printf("BEAT,%u,%u,%u\r\n",
                               (unsigned)cur_bpm, (unsigned)cur_cls, (unsigned)cur_rr);

                        if (avg_rr == 0U) {
                            avg_rr = cur_rr;
                        } else {
                            int32_t diff = (int32_t)cur_rr - (int32_t)avg_rr;
                            avg_rr = (uint32_t)((int32_t)avg_rr + (diff >> 2));
                        }
                    }
                }
            }

            usleep(STREAM_STEP_US);
        }
    }
    return 0;
}