#include <stdio.h>
#include <stdint.h>
#include "xil_printf.h"
#include "xil_io.h"
#include "xil_cache.h"
#include "sleep.h"
#include "ecg_data.h"

/* -------------------------------------------------------------------------
 * Hardware Base Addresses (verify against xparameters.h if changed)
 * ------------------------------------------------------------------------- */
#define ECG_IP_BASE     0x40000000U
#define AXI_DMA_BASE    0x40400000U

/* ECG IP AXI4-Lite Register Offsets */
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

#define N_SAMPLES       3600
#define STREAM_STEP_US  2777   /* ~360 Hz real-time pacing (1 / 360 s) */

/* 32-byte cache-aligned DDR3 buffers */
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

static void run_pl_dma(uint32_t *pl_cycles, uint32_t *pl_e2e_ticks,
                       uint32_t *bpm, uint32_t *cls, uint32_t *rr, uint32_t *peaks) {
    /* Soft-reset ECG IP */
    Xil_Out32(ECG_IP_BASE + ECG_REG_CTRL, 1U);
    usleep(10);
    Xil_Out32(ECG_IP_BASE + ECG_REG_CTRL, 0U);

    /* Reset DMA channels */
    Xil_Out32(AXI_DMA_BASE + DMA_MM2S_DMACR, 0x4U);
    Xil_Out32(AXI_DMA_BASE + DMA_S2MM_DMACR, 0x4U);
    while ((Xil_In32(AXI_DMA_BASE + DMA_MM2S_DMACR) & 0x4U) ||
           (Xil_In32(AXI_DMA_BASE + DMA_S2MM_DMACR) & 0x4U));

    Xil_DCacheFlushRange((UINTPTR)tx_buf, N_SAMPLES * sizeof(int32_t));
    Xil_DCacheFlushRange((UINTPTR)rx_buf, N_SAMPLES * sizeof(uint32_t));

    uint64_t t1 = gt_read();

    /* Start S2MM (PL -> DDR3) */
    Xil_Out32(AXI_DMA_BASE + DMA_S2MM_DMACR, 0x1U);
    Xil_Out32(AXI_DMA_BASE + DMA_S2MM_DA, (UINTPTR)rx_buf);
    Xil_Out32(AXI_DMA_BASE + DMA_S2MM_LENGTH, N_SAMPLES * sizeof(uint32_t));

    /* Start MM2S (DDR3 -> PL) */
    Xil_Out32(AXI_DMA_BASE + DMA_MM2S_DMACR, 0x1U);
    Xil_Out32(AXI_DMA_BASE + DMA_MM2S_SA, (UINTPTR)tx_buf);
    Xil_Out32(AXI_DMA_BASE + DMA_MM2S_LENGTH, N_SAMPLES * sizeof(int32_t));

    /* Wait for completion */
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
    /* Enable Cortex-A9 Global Timer */
    Xil_Out32(GTIMER_CTRL, 0x1U);

    /* Load MIT-BIH Record 100 into TX buffer */
    for (int i = 0; i < N_SAMPLES; i++) {
        tx_buf[i] = (int32_t)ecg_rec100[i];
    }

    uint32_t pl_cycles = 0, pl_e2e_ticks = 0;
    uint32_t bpm = 0, cls = 0, rr = 0, peaks = 0;

    /* Known verified full M1-M5 PS-only reference (us) */
    const double ps_only_us = 6366.95;

    xil_printf("LIVE_START\r\n");

    while (1) {
        /* 1. Run full 3,600-sample PL pipeline via AXI-DMA */
        run_pl_dma(&pl_cycles, &pl_e2e_ticks, &bpm, &cls, &rr, &peaks);

        double pl_comp_us = (double)pl_cycles / 100.0;
        double pl_e2e_us  = (double)pl_e2e_ticks / GT_TICKS_PER_US;
        double sp_e2e     = (pl_e2e_us > 0.0) ? (ps_only_us / pl_e2e_us) : 0.0;
        double sp_comp    = (pl_comp_us > 0.0) ? (ps_only_us / pl_comp_us) : 0.0;

        /* 2. Send compact benchmark header once per 10 s cycle */
        printf("META,%u,%u,%u,%u,%u,%.2f,%.2f,%.2f,%.2f\r\n",
               (unsigned)bpm, (unsigned)cls, (unsigned)rr, (unsigned)peaks,
               (unsigned)pl_cycles, pl_e2e_us, ps_only_us, sp_e2e, sp_comp);

        /* 3. Stream filtered ECG + R-peak flag in real time (~360 Hz) */
        for (int i = 0; i < N_SAMPLES; i++) {
            int16_t bp_sample = (int16_t)(rx_buf[i] & 0xFFFFU);
            uint8_t pk_flag   = (uint8_t)((rx_buf[i] >> 16) & 0x1U);
            printf("S,%d,%d,%u\r\n", i, (int)bp_sample, (unsigned)pk_flag);
            usleep(STREAM_STEP_US);
        }
    }
    return 0;
}