import os

VEC_DIR = r"E:\ECG_Cardiac_Arrhythmia_Diagnostic_SoC\vectors"
in_path    = os.path.join(VEC_DIR, "expected_m3.hex")
out_path   = os.path.join(VEC_DIR, "expected_m4_peaks.hex")
truth_path = os.path.join(VEC_DIR, "rpeak_truth.txt")

INIT_LEN = 360
REFRACTORY_LEN = 72

with open(in_path, "r") as f:
    m3_samples = [int(line.strip(), 16) for line in f if line.strip()]

state = 0  # 0 = INIT, 1 = DETECT
init_max = 0
prev_val = 0
prev2_val = 0
refractory_cnt = 0
spki = 0
npki = 0
thresh_i1 = 0
thresh_i2 = 0

detected_peaks = []

for sample_idx, x in enumerate(m3_samples):
    if state == 0:
        if x > init_max:
            init_max = x
        if sample_idx == INIT_LEN - 1:
            spki = init_max
            npki = init_max >> 3
            diff = (spki - npki) if spki > npki else 0
            thresh_i1 = npki + (diff >> 2)
            thresh_i2 = thresh_i1 >> 1
            state = 1
    else:
        is_local_peak = (prev_val > prev2_val) and (prev_val >= x)
        was_refractory_zero = (refractory_cnt == 0)

        if refractory_cnt > 0:
            refractory_cnt -= 1

        if is_local_peak and was_refractory_zero:
            if prev_val > thresh_i1:
                detected_peaks.append(sample_idx - 1)
                spki = (prev_val >> 3) + spki - (spki >> 3)
                refractory_cnt = REFRACTORY_LEN
            else:
                npki = (prev_val >> 3) + npki - (npki >> 3)

            diff = (spki - npki) if spki > npki else 0
            thresh_i1 = npki + (diff >> 2)
            thresh_i2 = thresh_i1 >> 1

    prev2_val = prev_val
    prev_val = x

with open(out_path, "w") as f:
    for p in detected_peaks:
        f.write(f"{p:08X}\n")

print(f"Detected {len(detected_peaks)} R-peaks -> {out_path}")
print("Peak indices:", detected_peaks)

if os.path.exists(truth_path):
    with open(truth_path, "r") as f:
        truth = [int(line.strip()) for line in f if line.strip()]
    # Account for filter group delay (~40 samples) during quick sanity printout
    print(f"MIT-BIH ground-truth annotations in segment: {len(truth)}")