# MIT-BIH source records

This directory contains a subset of the [MIT-BIH Arrhythmia Database](https://physionet.org/content/mitdb/1.0.0/) used by the ECG SoC project. The original recordings contain two channels sampled at 360 Hz. The vector exporters read channel 0 as digital values.

## File types

| Extension | Purpose |
| --- | --- |
| `.dat` | Digitized ECG signal data |
| `.hea` | WFDB record metadata |
| `.atr` | Reference annotations, including beats and other events |
| `.xws` | Waveform viewer settings when supplied |

The checked-in records include 100–109 and 111–112. Additional files such as `102-0.atr` and `108.at_` are present. Use the matching `.hea` and `.dat` files when reading a record with WFDB.

## Multi-record demo

`export_10_records.py` requests the first 3,600 samples of records 100, 101, 103, 106, 123, 209, 212, 119, 200 and 208. Several requested records are absent from this directory. Obtain the missing records from PhysioNet before regenerating the full header. The exporter skips missing records, which changes record indices and the generated record count.

The labels in the demo are segment names. They do not imply that every beat in a segment has the same annotation.

## Digital preprocessing

The scripts read the first channel with `physical=False`, subtract 1,024 and clamp to signed 16-bit integers. Check the record header and calibration metadata when adapting this preprocessing to other datasets.

## Citation

Moody, G. and Mark, R. (2005). *MIT-BIH Arrhythmia Database*, version 1.0.0. PhysioNet. [DOI 10.13026/C2F305](https://doi.org/10.13026/C2F305). Consult the dataset page for usage terms and recommended citations.
