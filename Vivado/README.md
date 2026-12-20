# Vivado hardware project

The target is the ZedBoard's Zynq-7000 `xc7z020clg484-1`, with a 100 MHz PL clock in the project brief. The archive contains the Verilog RTL, testbenches and Vivado-generated project artifacts.

## Open the project

Extract `ECG_Cardiac_Arrhythmia_Diagnostic_SoC_Vivado.zip` into a working directory and open the `.xpr` inside the extracted project folder with Vivado 2025.2. A separate top-level `.xpr` is also tracked here. The archive provides the source tree referenced by the project.

| Source location inside the extracted project | Contents |
| --- | --- |
| `*.srcs/sources_1/new/` | M1–M5, `ecg_soc_top.v` and `ecg_ip_axi_wrapper.v` |
| `*.srcs/sim_1/new/` | Five `tb_ecg_*.v` behavioral testbenches |
| `*.runs/synth_1/` | Archived synthesis utilization report |
| `*.sim/sim_1/behav/xsim/` | Generated simulation files |

If Vivado reports missing sources, add the Verilog files from the extracted `.srcs` tree and the testbenches as simulation sources. Set `ecg_soc_top` as the RTL pipeline top or `ecg_ip_axi_wrapper` as the register-wrapper top for standalone elaboration.

## Behavioral simulation

1. Edit each testbench's `$readmemh` paths to point to the local [vectors](../vectors/README.md) directory. The archived testbenches use an author-specific `E:/` path.
2. Set the desired testbench as simulation top and run Behavioral Simulation.
3. Review the mismatch count and PASS message in the simulator transcript. Repeat for each stage.

| Testbench | Reference input | Expected output |
| --- | --- | --- |
| `tb_ecg_bandpass_filter` | `ecg_in.hex` | `expected_m1.hex` |
| `tb_ecg_deriv_square` | `expected_m1.hex` | `expected_m2.hex` |
| `tb_ecg_mwi` | `expected_m2.hex` | `expected_m3.hex` |
| `tb_ecg_rpeak_fsm` | `expected_m3.hex` | `expected_m4_peaks.hex` |
| `tb_ecg_classifier` | `expected_m4_peaks.hex` | `expected_m5.hex` |

## Integration

`ecg_soc_top` connects the five stages. The output word places the filtered ECG in bits [15:0] and the peak pulse in bit 16. The peak index is reported separately by M4. The archived top does not provide a TLAST port. Verify sample and peak alignment, backpressure and packet framing in an integrated simulation before connecting to DMA.

The intended block design uses Zynq PS, a 100 MHz fabric clock, AXI DMA in simple mode, an AXI memory interconnect and the ECG AXI4-Lite wrapper. The brief assigns the ECG registers to `0x40000000` and DMA to `0x40400000`. Verify these addresses in Address Editor. The archived project does not include a ready-to-open block design, XSA or bitstream. Recreate the block design and supply the required stream framing before hardware export.

## ECG register map

Offsets are relative to the ECG IP base. CONTROL bit 0 holds the core in synchronous reset until cleared.

| Offset | Register | Access | Meaning |
| --- | --- | --- | --- |
| `0x00` | CONTROL | R/W | Soft reset, bit 0 |
| `0x04` | STATUS | R | Sticky class-valid bit 0 and peak-seen bit 1 |
| `0x08` | BPM | R | 10-bit integer BPM |
| `0x0C` | CLASS_ID | R | 2-bit class |
| `0x10` | PEAK_COUNT | R | Detected peaks |
| `0x14` | PEAK_IDX | R | Latest peak sample index |
| `0x18` | RR_INTERVAL | R | Samples between the latest peaks |
| `0x1C` | CYCLE_COUNT | R | Accepted input transfers since reset |

## Implementation

Constrain the PL clock to 10 ns and verify all clock and reset connections. Run synthesis, implementation and bitstream generation on the integrated design. Review utilization and timing reports, then export the hardware for [Vitis](../Vitis/README.md).

The project brief reports 1,046 LUTs, 997 FFs, zero BRAM and one DSP48E1 for the ECG core. It reports routed WNS of +0.721 ns, WHS of +0.032 ns and WPWS of +3.750 ns at 100 MHz. These figures require a fresh implementation to reproduce. The archived synthesis report is under `*.runs/synth_1/`.
