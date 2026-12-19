import os

VEC_DIR = r"E:\ECG_Cardiac_Arrhythmia_Diagnostic_SoC\vectors"
in_path  = os.path.join(VEC_DIR, "expected_m2.hex")
out_path = os.path.join(VEC_DIR, "expected_m3.hex")

WIN_LEN = 54

with open(in_path, "r") as f:
    m2_samples = [int(line.strip(), 16) for line in f if line.strip()]

delay_line = [0] * WIN_LEN
win_sum = 0
m3_out = []

for x in m2_samples:
    win_sum_next = win_sum + x - delay_line[WIN_LEN - 1]
    out_val = (win_sum_next >> 6) & 0xFFFFFFFF
    m3_out.append(out_val)
    delay_line = [x] + delay_line[:-1]
    win_sum = win_sum_next

with open(out_path, "w") as f:
    for v in m3_out:
        f.write(f"{v:08X}\n")

print(f"Generated {len(m3_out)} samples -> {out_path}")