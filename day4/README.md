# Day 4: Analysis and 0.55 T QC / Segmentation

## Files
- `analyze.py`: Stage 5 script. Reads `dwi.nii.gz`, `bvals`, `bvecs` and writes `adc.nii.gz`, `metrics.json`, `adc_se.nii.gz`, `ivim_f.nii.gz`, `ivim_dstar.nii.gz`, `p_ivim.nii.gz`, `ivim_q.nii.gz`.
- `qc-segmentation/qc_and_segment.py`: Standalone QC and 4D Random Walker segmentation module for 0.55 T ZEBRA BIDS scans.
- `qc-segmentation/qc_segmentation_Reb.ipynb`: Rebekka's Day 4 QC and segmentation tests.
- `qc-segmentation/qc_segmentation_ZS.ipynb`, `qc_helpers.py`: ZS's DTIPlayground + Rayleigh QC, segmentation tests, rank-4 CRLB, and multi-TE MD analysis.
- `figures/analysis_overview.png`: Stage 5 maps from `./run_pipeline.sh`.

## Stage 5 Methods: Chosen vs. Rejected (`analyze.py`)
| Component | Chosen | Rejected / Note |
|---|---|---|
| Noise and QC | Background Rayleigh noise (`~binary_dilation(mask, 2)`, `sigma_bg = median(std_bg) / 0.655`, outlier `> 1.5x` median std). | MP-PCA rejected: with our single-slice patch geometry it reported an unphysical SNR of ~180 (too few patch voxels for the number of volumes). |
| ADC and SE | Weighted log-linear fit (`mm^2/s`, `NaN` outside mask or bad fits) + analytical CRLB SE. | Unweighted log-linear fit amplifies high-b noise. |
| IVIM and FDR | Bounded 2-compartment IVIM + AICc weights (`p_ivim.nii.gz`) + nested F-test BH-FDR (`ivim_q.nii.gz`). | Strict at `n = 7` with 3 kicked frames (`frac_ivim_fdr05 = 0.0`). |

## Stage 5 Live Run (`./run_pipeline.sh`, `output/metrics.json`)
- Rayleigh QC: `bg_noise_sigma = 0.3742`, `snr_b0 = 39.45`, `noisy_volumes = "2,4"` (catches kick ghosting on vols 2 and 4).
- ADC and CRLB: 2,298 / 2,963 valid voxels (77.6%; dark flow-dephasing jets masked as `NaN`), mean `1.127e-3 mm^2/s`, median `0.703e-3 mm^2/s` (IQR `0.768e-3`), median CRLB SE `0.090e-3 mm^2/s` (14.2% relative SE).
- IVIM: mean `f = 0.205`, median `f = 0.161` (IQR `0.181`), median `D* = 0.189 mm^2/s`, 0.78% with `P(IVIM | data) > 0.5`. The ~0.14-0.16 baseline `f` comes from having no dummy scan on vol 0 in Day 1's sequence.

![Stage 5 analysis overview](figures/analysis_overview.png)

## 0.55 T ZEBRA QC and Multi-TE MD (`qc_and_segment.py`, 102 vols, 4 mm voxels)
- Combined QC caught 3/4 planted faults. Tuned DTIPlayground (`dmriprep -t 1`, interlace `3.0 deg / 5.0 mm`) flagged 7 vols (`4, 7, 10, 52, 55, 58, 93`; 2/4 faults). Adding background Rayleigh QC (`> 1.5x` shell median) caught vol 20 (`b = 30, TE = 205 ms`, `bg_std = 30.29`, 2.88x median, 0 false alarms) for 8 flagged total (`bg_noise_sigma_median = 15.92`). Missed vol 79 (`b = 500, TE = 161 ms`, localized ~10% intensity drop across slices 26-28). Reference-free checks tested to catch it: within-shell slice medians, 90th-percentile ratios, within-shell slice correlation, echo-triplet correlation (TE 117/161/205 ms), local bright-tissue ratios (within-shell and across echoes), leave-one-volume-out isotropic `MD + T2*` log-residuals (`b >= 100`), and 3-slice flanking contrast against slices 25 and 29. Why it escaped: correlation metrics are invariant to a uniform scale drop, and at high b-values normal motion, anisotropy, and edge-slice variance dominate. Even on the tightest level-sensitive check (3-slice flanking contrast on raw leave-one-out log-residuals), the intact null distribution gives a minimum detectable drop of 24.6% at 1 FP/scan (28.3% at 0 FP), placing vol 79 (-7.5%, rank 40/63) well below the reference-free detection limit with no downstream impact (Dice 0.963).
- Rejected DTIPlayground modules on preprocessed placenta data: `BRAIN_Mask` (assumes brain), `EDDYMOTION_Correct` (assumes rigid head and dense directions), `GIBBS_Correct` (must run before resampling).
- Tensor rank and multi-TE MD: `tensor_design_rank = 4`, `fa_valid = false` (3 directions identify MD only). TE117 MD = `2.852e-3 mm^2/s` (CRLB SE `0.164e-3`, ~5.8%; `t2_ratio = 0.5885`). Multi-TE MD after QC (mean / median, IQR in `10^-3 mm^2/s`): TE117 `2.852 / 2.646` (0.826), TE161 `2.741 / 2.616` (0.754), TE205 `2.589 / 2.539` (0.728).

## Unsupervised Segmentation Benchmark (vs. 625.3 ml Reference)

| Method | Volume (ml) | Dice | MSD (mm) | HD95 (mm) | Status |
|---|---:|---:|---:|---:|---|
| Random Walker + IVIM (4D) | 734 | 0.675 | 5.4 | 13.3 | Chosen (`qc_and_segment.py`) |
| Random Walker v2 (3D) | 733.0 | 0.674 | 5.4 | 13.3 | Baseline (min stability Dice 0.946) |
| Bright-ROI GMM (8) + IVIM | 653 | 0.656 | 6.1 | 15.0 | Rejected (higher MSD/HD95) |
| Euclidean baseline | 827 | 0.649 | 6.0 | 15.0 | Rejected (over-segmentation) |
| 3D Chan-Vese (affinity) | 1005 | 0.637 | 8.0 | 17.9 | Rejected (over-segmentation) |
| 3D Snake (MGAC smooth) | 1329 | 0.582 | 10.6 | 20.8 | Rejected (bleeds across 4 mm edges) |
| 3D Snake (MGAC trim) | 0 | 0.000 | - | - | Rejected (collapsed) |

- Stability and ablation: 1 component, `segmentation_ok = True`, stability Dice 0.946 (vs. DTIPlayground MD), 0.960 (vs. no QC), 0.963 (vs. undamaged). MD (Dice 0.674) beat MSK (0.664) and no diffusion map (0.665). Headless `qc_and_segment()` ran in 106 s (`dmriprep -t 1`) and matched the notebook mask (Dice 1.000).
