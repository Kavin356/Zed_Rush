# Zed Rush — ECG Arrhythmia Processing SoC

A fixed-point, Pan–Tompkins-inspired ECG processing prototype for the Digilent ZedBoard. The design targets the Zynq-7000 `xc7z020clg484-1` with a 100 MHz programmable-logic clock. Recorded MIT-BIH samples are replayed from DDR3 through AXI DMA, processed in Verilog, and returned to the ARM Cortex-A9 for telemetry over USB-UART.

This is an engineering research and demonstration project. The four rule-based labels are not a validated clinical diagnosis.

## Architecture

```text
DDR3 → DMA MM2S → M1 bandpass → M2 derivative/square → M3 integration → M4 R peaks → M5 RR/BPM/class
                       │                                          │               │
                       └──────── filtered sample ─────────────────┘               │
                                  ↓                                                ↓
                          DMA S2MM → DDR3                           AXI4-Lite → ARM PS → UART
```

The intended system uses simple-mode AXI DMA and an AXI4-Lite register wrapper. The archived RTL exposes valid/ready streams. Its top-level ports do not expose TLAST, and the archive does not contain a block design or an exported XSA. See [Vivado](Vivado/README.md) for integration and rebuild considerations.

## Processing stages

| Stage | RTL | Function |
| --- | --- | --- |
| M1 | `ecg_bandpass_filter.v` | Cascaded running sums and high-pass subtraction, with signed 16-bit saturation. |
| M2 | `ecg_deriv_square.v` | Five-point derivative, arithmetic right shift by 3, then squaring. |
| M3 | `ecg_mwi.v` | 54-sample moving sum, scaled by a right shift of 6. |
| M4 | `ecg_rpeak_fsm.v` | 360-sample initialization, local-maximum detection, adaptive threshold and 72-sample refractory period. |
| M5 | `ecg_classifier.v` | RR intervals, integer BPM and four-class rule-based output. |

At 360 samples/s, 54 samples span 150 ms and 72 samples span 200 ms. M4 tracks two threshold values, with the primary threshold used for detection. M5 divides 21,600 by the RR interval and clamps BPM to 10 bits. The PVC heuristic takes priority when the interval is below 80% of the running RR average.

| Class ID | Label | Rule |
| --- | --- | --- |
| 0 | Normal | Remaining intervals from 216 to 360 samples |
| 1 | Bradycardia | RR > 360 samples |
| 2 | Tachycardia | RR < 216 samples |
| 3 | PVC | 5 × RR < 4 × previous average RR, once an average exists |

These rules use timing alone. A premature interval can have causes other than a ventricular contraction.

## Repository guide

| Location | Contents |
| --- | --- |
| [Database](Database/README.md) | MIT-BIH record files included in the repository |
| [vectors](vectors/README.md) | Record 100 input, expected stage outputs, annotations and C header |
| [Vivado](Vivado/README.md) | Vivado project file and archive containing RTL and simulation sources |
| [Vitis](Vitis/README.md) | Bare-metal C applications and ECG data headers |
| `gen_vectors.py`, `gen_m2_vectors.py` … `gen_m5_vectors.py` | Integer reference-vector generators |
| `export_10_records.py` | Multi-record C header exporter |

## Getting started

1. Install Vivado and Vitis 2025.2 with Zynq-7000 support. Use a ZedBoard and its USB-JTAG and USB-UART connections for a hardware demonstration.
2. Extract the Vivado ZIP into a working directory. Open the project inside the extracted folder. See the [Vivado guide](Vivado/README.md) for source paths and simulation setup.
3. Point the testbench `$readmemh` paths at this repository's `vectors` directory. Run the five behavioral testbenches and inspect their PASS or mismatch output.
4. Recreate or restore the Zynq block design and connect the ECG wrapper and DMA. Verify stream framing and address assignments before generating a bitstream and exporting hardware.
5. In Vitis, create a platform from the exported XSA and a standalone Cortex-A9 application. Choose one of the C entry points described in the [Vitis guide](Vitis/README.md).
6. For optional vector regeneration, install Python dependencies and edit the path constants in each script before running them in order.

```powershell
python -m pip install numpy wfdb
python gen_vectors.py
python gen_m2_vectors.py
python gen_m3_vectors.py
python gen_m4_vectors.py
python gen_m5_vectors.py
```

The scripts currently contain author-specific Windows paths. The checked-in vectors can be used without regenerating them.

## Reported results

The project brief reports the following results for Record 100 and a 100 MHz PL clock. These are historical measurements supplied with the project. Re-run simulation and implementation to confirm them for your build.

| Metric | Reported result |
| --- | --- |
| M1–M3 comparison | 3,600 samples per stage, zero mismatches |
| M4 / M5 comparison | 12 detected peaks / 11 classified intervals, zero mismatches |
| PL utilization | 1,046 LUTs, 997 FFs, 0 BRAM, 1 DSP48E1 |
| Routed timing at 100 MHz | WNS +0.721 ns, WHS +0.032 ns, WPWS +3.750 ns |
| PL active processing | 3,600 accepted samples, reported as 36.00 µs at 100 MHz |
| DMA end-to-end | Approximately 39 µs |
| PS-only M1–M5 baseline | Approximately 6.37 ms at `-O0` |
| Reported speedup | Approximately 163× end-to-end, 177× compute |
| R-peak sensitivity | 12/14 (85.7%) over the full segment, 12/12 (100%) in the reported detection window |

The RTL cycle counter counts accepted input transfers. It does not measure elapsed wall-clock time including stalls or pipeline drain. The reported speedups use an unoptimized PS baseline and should not be generalized to optimized software. The sensitivity figures depend on calibration and boundary exclusions, and do not establish clinical accuracy.

## Demo and limitations

The multi-record firmware sends `META`, `S` and `BEAT` lines and accepts digits 0–9 or `n` / `p` over UART. The single-record firmware sends a different `META` format. See [Vitis](Vitis/README.md) for details. The Python plotting scripts and a ready-to-use XSA or bitstream are not included as separate files in this repository. The supplied brief describes a live plot and an HDMI dashboard as demo work and a possible enhancement respectively.

## Data attribution

ECG data originates from the [MIT-BIH Arrhythmia Database on PhysioNet](https://physionet.org/content/mitdb/1.0.0/). Cite Moody and Mark, *MIT-BIH Arrhythmia Database*, version 1.0.0, [DOI 10.13026/C2F305](https://doi.org/10.13026/C2F305). See the dataset page for usage terms and citation guidance.
