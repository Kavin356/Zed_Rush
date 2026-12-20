import os
import numpy as np
import wfdb

# -------------------------------------------------------------------------
# Paths (explicitly points to the MIT-BIH folder containing 100.dat, etc.)
# -------------------------------------------------------------------------
PRIMARY_DIR = r"E:\ECG_Cardiac_Arrhythmia_Diagnostic_SoC\mit-bih-arrhythmia-database-1.0.0"
SCRIPT_DIR  = os.path.dirname(os.path.abspath(__file__))
DATA_DIR    = PRIMARY_DIR if os.path.exists(os.path.join(PRIMARY_DIR, "100.dat")) else SCRIPT_DIR

OUT_H  = r"E:\ecg_soc\vitis_ws\ecg_app\src\ecg_multi_data.h"
N_SAMP = 3600

# 10 segments (record_id, sampfrom, label) covering all 4 categories
RECORD_PLAN = [
    ("100", 0, "NORMAL #1 (Rec 100)"),
    ("101", 0, "NORMAL #2 (Rec 101)"),
    ("103", 0, "NORMAL #3 (Rec 103)"),
    ("106", 0, "BRADY #1 (Rec 106)"),
    ("123", 0, "BRADY #2 (Rec 123)"),
    ("209", 0, "TACHY #1 (Rec 209)"),
    ("212", 0, "TACHY #2 (Rec 212)"),
    ("119", 0, "PVC #1 (Rec 119)"),
    ("200", 0, "PVC #2 (Rec 200)"),
    ("208", 0, "PVC #3 (Rec 208)"),
]

def load_segment(rec_id, start):
    path = os.path.join(DATA_DIR, rec_id)
    rec = wfdb.rdrecord(
        path,
        sampfrom=start,
        sampto=start + N_SAMP,
        channels=[0],
        physical=False,
    )
    # Remove MIT-BIH DC offset (1024) and clamp to signed 16-bit
    sig = rec.d_signal[:, 0].astype(np.int32) - 1024
    return np.clip(sig, -32768, 32767).astype(np.int16)

print(f"Using DATA_DIR: {DATA_DIR}")

segments = []
labels = []
for rec_id, start, lbl in RECORD_PLAN:
    dat_path = os.path.join(DATA_DIR, f"{rec_id}.dat")
    if os.path.exists(dat_path):
        seg = load_segment(rec_id, start)
        segments.append(seg)
        labels.append(lbl)
        print(f"Loaded {lbl}")
    else:
        print(f"WARNING: {dat_path} not found, skipping.")

os.makedirs(os.path.dirname(OUT_H), exist_ok=True)
with open(OUT_H, "w") as f:
    f.write("#ifndef ECG_MULTI_DATA_H\n#define ECG_MULTI_DATA_H\n\n")
    f.write("#include <stdint.h>\n\n")
    f.write(f"#define NUM_RECORDS {len(segments)}\n")
    f.write(f"#define N_SAMPLES   {N_SAMP}\n\n")

    f.write("static const char *ECG_RECORD_LABELS[NUM_RECORDS] = {\n")
    for lbl in labels:
        f.write(f'    "{lbl}",\n')
    f.write("};\n\n")

    f.write("static const int16_t ECG_RECORDS[NUM_RECORDS][N_SAMPLES] = {\n")
    for idx, seg in enumerate(segments):
        f.write(f"    {{ /* {labels[idx]} */\n        ")
        for i, v in enumerate(seg):
            f.write(f"{int(v)},")
            if (i + 1) % 16 == 0 and i != N_SAMP - 1:
                f.write("\n        ")
        f.write("\n    },\n")
    f.write("};\n\n#endif\n")

print(f"\nGenerated {OUT_H} with {len(segments)} records.")