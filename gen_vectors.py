import os
import numpy as np
import wfdb

# --- EDIT THIS PATH if 100.dat is inside a subfolder ---
DATA_DIR = r"E:\ECG_Cardiac_Arrhythmia_Diagnostic_SoC\mit-bih-arrhythmia-database-1.0.0"
OUT_DIR  = r"E:\ECG_Cardiac_Arrhythmia_Diagnostic_SoC\vectors"
RECORD   = "100"          # MIT-BIH record 100 (mostly Normal sinus rhythm)
N_SAMPLES = 3600          # 10 seconds at 360 Hz

os.makedirs(OUT_DIR, exist_ok=True)

# 1. Load raw ADC integer samples (digital=True keeps exact integer values)
record_path = os.path.join(DATA_DIR, RECORD)
rec = wfdb.rdrecord(record_path, sampfrom=0, sampto=N_SAMPLES, channels=[0], physical=False)
ann = wfdb.rdann(record_path, 'atr', sampfrom=0, sampto=N_SAMPLES)

# Remove DC baseline offset (MIT-BIH baseline is ~1024) and cast to signed 16-bit
raw_ecg = (rec.d_signal[:, 0].astype(np.int32) - 1024)
raw_ecg = np.clip(raw_ecg, -32768, 32767).astype(np.int16)

print(f"Loaded record {RECORD}: {len(raw_ecg)} samples @ {rec.fs} Hz")
print(f"Ground-truth beat annotations in segment: {len(ann.sample)}")

# 2. Exact integer golden model matching Module 1 (ecg_bandpass_filter.v)
x_d  = [0] * 6
s1   = 0
s1_d = [0] * 6
s2   = 0
lp_d = [0] * 32
lp_sum = 0

m1_out = []
for sample in raw_ecg:
    x = int(sample)
    s1_next     = s1 + x - x_d[5]
    s2_next     = s2 + s1_next - s1_d[5]
    lp_sum_next = lp_sum + s2_next - lp_d[31]
    hp_wide     = (lp_d[15] << 5) - lp_sum_next
    hp_shifted  = hp_wide >> 5  # Python arithmetic right shift for ints

    # Saturate to signed 16-bit
    if hp_shifted > 32767:
        y = 32767
    elif hp_shifted < -32768:
        y = -32768
    else:
        y = hp_shifted

    m1_out.append(y)

    # Shift delay lines
    x_d  = [x] + x_d[:-1]
    s1   = s1_next
    s1_d = [s1_next] + s1_d[:-1]
    s2   = s2_next
    lp_d = [s2_next] + lp_d[:-1]
    lp_sum = lp_sum_next

# 3. Export Vivado .hex files (16-bit two's complement)
def write_hex(filepath, values):
    with open(filepath, "w") as f:
        for v in values:
            f.write(f"{(int(v) & 0xFFFF):04X}\n")

write_hex(os.path.join(OUT_DIR, "ecg_in.hex"), raw_ecg)
write_hex(os.path.join(OUT_DIR, "expected_m1.hex"), m1_out)

# 4. Export Vitis C header (ecg_data.h) for ZedBoard DDR3
with open(os.path.join(OUT_DIR, "ecg_data.h"), "w") as f:
    f.write("#ifndef ECG_DATA_H\n#define ECG_DATA_H\n\n#include <stdint.h>\n\n")
    f.write(f"#define ECG_NUM_SAMPLES {len(raw_ecg)}\n")
    f.write("static const int16_t ecg_rec100[ECG_NUM_SAMPLES] = {\n    ")
    for i, v in enumerate(raw_ecg):
        f.write(f"{int(v)}")
        if i < len(raw_ecg) - 1:
            f.write(", ")
        if (i + 1) % 16 == 0:
            f.write("\n    ")
    f.write("\n};\n\n#endif\n")

# 5. Export ground-truth R-peak indices for sensitivity checking
with open(os.path.join(OUT_DIR, "rpeak_truth.txt"), "w") as f:
    for s in ann.sample:
        f.write(f"{s}\n")

print(f"Done! Files saved to: {OUT_DIR}")