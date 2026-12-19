import os

VEC_DIR = r"E:\ECG_Cardiac_Arrhythmia_Diagnostic_SoC\vectors"
in_path  = os.path.join(VEC_DIR, "expected_m1.hex")
out_path = os.path.join(VEC_DIR, "expected_m2.hex")

def to_signed16(val):
    val &= 0xFFFF
    return val - 0x10000 if val >= 0x8000 else val

with open(in_path, "r") as f:
    m1_samples = [to_signed16(int(line.strip(), 16)) for line in f if line.strip()]

x_d = [0, 0, 0, 0]  # x[n-1], x[n-2], x[n-3], x[n-4]
m2_out = []

for x in m1_samples:
    deriv_wide = 2 * x + x_d[0] - x_d[2] - 2 * x_d[3]
    deriv_scaled = deriv_wide >> 3  # Python arithmetic right shift
    sq = deriv_scaled * deriv_scaled
    m2_out.append(sq & 0xFFFFFFFF)
    x_d = [x] + x_d[:-1]

with open(out_path, "w") as f:
    for v in m2_out:
        f.write(f"{v:08X}\n")

print(f"Generated {len(m2_out)} samples -> {out_path}")