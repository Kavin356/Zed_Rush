# Vitis bare-metal firmware

The C applications target the Zynq Cortex-A9 standalone environment. They replay ECG data through the PL using AXI DMA, read telemetry through AXI4-Lite, and emit serial output.

## Files

| File | Purpose |
| --- | --- |
| `main.c` | Multi-record replay, UART record selection, per-beat messages and benchmark metadata |
| `main_live.c` | Single-record replay and paced waveform output |
| `ecg_data.h` | Record 100 sample array |
| `ecg_multi_data.h` | Ten labeled 3,600-sample segments |

Build one entry point at a time because both C files define `main`. Keep the matching header in the application's source directory.

## Build and run

1. Export an XSA with the bitstream from a working Vivado block design. See the [Vivado guide](../Vivado/README.md).
2. In Vitis 2025.2, create a platform from the XSA and a standalone application for the Cortex-A9. Add the selected C source and its header.
3. Check the ECG IP and DMA addresses against the hardware address map. The examples use `0x40000000` and `0x40400000`.
4. Configure the UART as the BSP standard output and input for the multi-record application. Build, program the FPGA and launch the application on the board.
5. Open the board's UART at 115,200 baud, 8N1. COM18 was used in the project brief. The port name can differ on your computer.

The code resets the ECG core and DMA, flushes the TX/RX buffers, starts S2MM before MM2S, waits for completion and invalidates the RX cache. Confirm that the DMA framing matches the hardware design. The example polling loops have no timeout.

## Serial format

`main.c` accepts `0`–`9` to select a record, `n` for next and `p` for previous. It emits the following comma-separated lines.

| Prefix | Fields after prefix |
| --- | --- |
| `META` | record index, label, BPM, summary class, RR, peak count, PL cycles, DMA µs, reference PS µs, end-to-end speedup, compute speedup |
| `S` | sample index, signed filtered sample, peak flag |
| `BEAT` | BPM, class ID, RR |

The per-beat messages are computed in C from peak flags in the returned stream. The summary class is derived by scanning the stream. The single-record `main_live.c` emits `LIVE_START`, a shorter `META` line and `S` lines. It does not implement record switching.

The firmware uses a 2,777 µs delay between lines as approximate pacing. UART transmission and processing add overhead. A plotter can consume these messages, but the Python plotting programs described in the project brief are not included here.

## Timing

The code enables the Cortex-A9 global timer and reads its 64-bit counter using a stable high/low/high read. Conversion assumes 333.333 MHz. Confirm the actual PS clock before using the numbers on a different platform. The examples use a hard-coded PS reference of 6,366.95 µs for speedup calculations. They do not run a fresh PS-only benchmark.

The PL register counts accepted input samples. For end-to-end timing, the firmware measures from before DMA startup until both channels report idle. Results depend on the clock and platform configuration.

The multi-record application uses floating-point `printf` formatting for timing. Ensure the BSP and linker configuration support it if the metadata fields do not print correctly.
