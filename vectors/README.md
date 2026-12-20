# Golden reference vectors

These files hold the Record 100 benchmark segment and integer reference outputs for the five ECG stages. The segment contains 3,600 samples at 360 Hz.

| File | Contents |
| --- | --- |
| `ecg_in.hex` | Signed 16-bit input in two's complement, one 4-digit hex value per line |
| `expected_m1.hex` | Signed 16-bit bandpass output |
| `expected_m2.hex` | Unsigned 32-bit squared derivative |
| `expected_m3.hex` | Unsigned 32-bit scaled moving-window sum |
| `expected_m4_peaks.hex` | Detected sample indices in hex |
| `expected_m5.hex` | Packed RR, BPM and class for successive detected peaks |
| `rpeak_truth.txt` | Decimal annotation sample indices from Record 100 |
| `ecg_data.h` | C array `ecg_rec100` for firmware replay |

M5 words use bits [31:16] for RR, [15:6] for BPM and [1:0] for class. The first detected peak initializes the interval calculation. The Python generator masks RR to 16 bits when packing.

## Regenerate

Install NumPy and WFDB. Edit the hard-coded `DATA_DIR`, `OUT_DIR` or `VEC_DIR` values in the scripts to point to your local directories. Then run from the repository root in this order.

```powershell
python gen_vectors.py
python gen_m2_vectors.py
python gen_m3_vectors.py
python gen_m4_vectors.py
python gen_m5_vectors.py
```

The first script reads Record 100 and writes M1, the input, annotations and a C header. Each subsequent script consumes the previous stage's output. Back up any local edits before regenerating. `gen_vectors.py` exports annotation sample positions from the WFDB annotation file without filtering by annotation symbol. Review annotation types when calculating beat sensitivity.

## Simulation

Update the absolute `$readmemh` paths in the archived Vivado testbenches to this directory. Run the matching testbench for each stage and check its mismatch count. M4 excludes the initialization window and can have causal delay relative to the original ECG. Define a matching tolerance and boundary policy before comparing detections with reference annotations.
