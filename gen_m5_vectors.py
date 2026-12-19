import os

VEC_DIR  = r"E:\ECG_Cardiac_Arrhythmia_Diagnostic_SoC\vectors"
in_path  = os.path.join(VEC_DIR, "expected_m4_peaks.hex")
out_path = os.path.join(VEC_DIR, "expected_m5.hex")

CLS_NAME = {0: "NORMAL", 1: "BRADY", 2: "TACHY", 3: "PVC"}

with open(in_path, "r") as f:
    peaks = [int(line.strip(), 16) for line in f if line.strip()]

has_avg = False
avg_rr = 0
results = []

for i in range(1, len(peaks)):
    rr = peaks[i] - peaks[i - 1]
    if rr <= 0:
        continue

    if not has_avg:
        avg_rr_next = rr
        cls_id = 1 if rr > 360 else (2 if rr < 216 else 0)
    else:
        avg_rr_next = avg_rr + ((rr - avg_rr) >> 2)
        if (5 * rr) < (4 * avg_rr):
            cls_id = 3  # PVC
        elif rr > 360:
            cls_id = 1  # Bradycardia
        elif rr < 216:
            cls_id = 2  # Tachycardia
        else:
            cls_id = 0  # Normal

    bpm = min(1023, 21600 // rr)
    results.append((rr, bpm, cls_id))
    print(f"Beat #{i}: RR={rr:3d} samples  BPM={bpm:3d}  Class={cls_id} ({CLS_NAME[cls_id]})")

    avg_rr = avg_rr_next
    has_avg = True

# Pack into 32-bit hex: [31:16]=rr, [15:6]=bpm, [5:4]=0, [1:0]=class_id
with open(out_path, "w") as f:
    for rr, bpm, cls_id in results:
        packed = ((rr & 0xFFFF) << 16) | ((bpm & 0x3FF) << 4) | (cls_id & 0x3)
        f.write(f"{packed:08X}\n")

print(f"Saved {len(results)} beat classifications -> {out_path}")