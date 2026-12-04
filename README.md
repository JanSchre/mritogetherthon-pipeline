# Team 16: placenta diffusion MRI, from the sequence to the analysis

Our pipeline for the [MRI TogetherThon 2026](https://mritogether.esmrmb.org/26m/), one stage a day.
The contracts of the stages are in [`stages/`](stages).

```bash
./run_pipeline.sh            # all 5 stages, results in ./output
```

| Stage | Day | Folder | Status |
|---|---|---|---|
| sequence | 1 | [`day1`](day1) | done |
| simulation | 2 | [`day2/simulation`](day2/simulation) | done |
| reconstruction | 2 | [`day2/reconstruction`](day2/reconstruction) | done |
| postprocessing | 3 | [`day3`](day3) | done |
| analysis | 4 | [`day4`](day4) | done |

## 1. Sequence

Spin-echo EPI with ramp sampling, partial Fourier 6/8 and 3 navigators; one 3 mm slice,
240 × 120 mm, 128 × 64, TE 41.1 ms, TR 3 s. Seven volumes:
b = 0, 15, 30, 120, 180, 250, 350 s/mm², chosen with TADRED for placental IVIM. Details, checks and
the reasoning in [`day1/README.md`](day1/README.md).

![sequence diagram of one volume](day1/figures/sequence.png)

## 2. Simulation

The Day 1 sequence simulated with KomaMRI on the hands-on's 2D placenta phantom: maternal blood flow in the
intervillous space, breathing (5 mm, 12/min) and three fetal kicks placed on volumes 2, 4 and 6, all 21 s
in one run (`day2/simulation/simulate.jl`, ~3 min). `raw.mrd` holds 7 volumes × 48 lines, with the
3 navigators per volume flagged as navigation data. The hands-on's tasks, the simulated datasets, the
signal attenuation in high-flow regions and a finding on the steady state of our sequence are in
[`day2/README.md`](day2/README.md).

## 3. Reconstruction

`day2/reconstruction/recon.py` (~5 s): ramp-sampling regridding from the trajectory of `sequence.seq`,
per-volume Nyquist ghost correction from each volume's 3 navigators (`navigator_phase`), 10-iteration
**seam-damped POCS** partial Fourier (`6/8`, `--pf damped-pocs` default; `--pf zero-fill` retained),
and 2D FFT → `dwi.nii.gz` (128 × 64 × 1 × 7). With a simulated 3 µs hardware delay, the navigator
correction brings the ghost from `64%` to `4%` of the object signal (background/object; `3%` without
delay) without the `π`-branch ambiguity observed in referenceless hybrid-phase estimation. Upgrading
partial Fourier from zero filling to seam-damped POCS cuts NRMSE by `37–39%` (`0.128 → 0.080` at
`b = 0`, `0.155 → 0.095` at `b = 500`) and edge Gibbs ringing by `35–48%` on `sequence_dwi.npz` while
preserving measured k-space samples to `< 4 × 10⁻¹⁵` and avoiding Homodyne halos around fast IVS flow
jets. Full method audit in [`day2/README.md`](day2/README.md).

![dwi.nii.gz of the pipeline, all volumes](day2/figures/dwi_overview_full_motion.png)

![N/2 ghost from a 3 µs hardware delay, without and with navigator correction](day2/figures/ghost_hwdelay3us.png)

## 4. Postprocessing

`day3/postprocess.py` reads the reconstructed `dwi.nii.gz` (kept as `dwi_recon.nii.gz`), `bvals`, and
`bvecs`, and writes the motion-corrected, denoised `dwi.nii.gz` in the exact same `128 × 64 × 1 × 7`
`float32` format (pure in-plane translations leave `bvecs` unchanged):

- **Contrast-invariant motion correction (`grad-pc`, default):** Combines the sub-pixel phase
  correlation from `day3/moco-phantom/moco_phantom_Reb.ipynb` (`pc_dy`, which avoided mutual-information
  scatter under cycling `b`-values) with 2-pass normalized gradient-magnitude phase correlation
  (`grad_mag` + `phase_cross_correlation`, `upsample_factor=20`), anchored to `b = 0`. Intensity
  phase correlation (`--moco-method pc`) and SimpleITK Mattes mutual information (`--moco-method mi`)
  are also available for comparison.
- **Noise-adaptive edge-preserving denoising (`nlm`, default; no MP-PCA):** Applies Non-Local Means
  (`denoise_nl_means`, `patch_size=3`, `patch_distance=4`, `h = 0.8 σ_bg / S_max`) inside the `b = 0`
  tissue mask (`> 10%` of 99th percentile, closed, hole-filled), parameterized by **background Rayleigh
  noise** (`σ_bg = median(std_bg) / 0.655` outside `binary_dilation(mask, 2)`). Background voxels outside
  the mask are left untouched so Stage 5 measures unaltered noise. Chambolle Total Variation
  (`--denoise tv`) and edge-corrected masked Gaussian (`--denoise masked-gauss`) are also supported.
  MP-PCA is explicitly excluded after it yielded an unphysical `~180` SNR (`179.7`, `rank = 70/102`) on
  spatially interpolated/few-volume data.

**Simulated KomaMRI phantom (`team16_full_motion_dwi.nii.gz` vs. `flow_only`):**

- Recovered breathing/kick `Δy` shifts across `b = 0, 15, 30, 120, 180, 250, 350 s/mm²`:
  `0.00, +4.41, +1.88, +1.59, +4.50, −0.09, +4.22 mm` (matching the prescribed
  `0, 4.5, 1.7, 1.7, 4.5, 0, 4.5 mm` breathing shifts without high-`b` contrast-drop bias).
- Mask NRMSE against `flow_only` drops from **`33.9%` (`0.339`) to `4.7%` (`0.047`)** (`35.1% → 4.9%`
  full FOV), with **`99.4%` edge-voxel signal retention** and **`0.08%`** max mean-curve change (`46 ms`
  for all 7 volumes; TV `weight=0.03` gave `95.2%` edge retention and `10.5%` mask NRMSE).

![Stage 4 postprocessing: before, after motion correction and NLM denoising, and difference](day3/figures/postprocess_overview.png)

## 5. Analysis

### 5.1 Pipeline Stage 5 — Simulated KomaMRI Placenta Phantom (`day4/analyze.py`)

`day4/analyze.py` reads the corrected `dwi.nii.gz`, `bvals`, and `bvecs` and writes `adc.nii.gz`
(`mm²/s`, `NaN` outside the tissue mask or invalid fits), `adc_se.nii.gz` (analytical Cramér–Rao lower
bound standard error), `ivim_f.nii.gz`, `ivim_dstar.nii.gz`, `p_ivim.nii.gz` (small-sample `AICc`
posterior probability `P(IVIM | data)`), `ivim_q.nii.gz` (nested F-test Benjamini–Hochberg FDR
q-values), and a flat `metrics.json`:

- **Background Rayleigh noise QC (never MP-PCA):** `bg_noise_sigma = 35.32` (finite-spin Monte-Carlo
  clutter floor), `snr_b0 = 32.27`, `n_noisy_volumes = 0` (`> 1.5×` median background std threshold).
- **Monoexponential ADC & CRLB:** `2,334 / 2,914` valid tissue voxels (`80.1%`), mean ADC
  `0.953 × 10⁻³ mm²/s`, median ADC `0.381 × 10⁻³ mm²/s` (IQR `0.585 × 10⁻³`), median analytical CRLB SE
  `0.110 × 10⁻³ mm²/s`.
- **Bounded 2-compartment IVIM & model selection:** mean `f = 0.194`, median `f = 0.149` (IQR `0.060`),
  `7.2%` of voxels with `P(IVIM | data) > 0.5` concentrated in the fast maternal spiral-artery jets.
  *(Because volume 0 lacks a dummy scan in Day 1's sequence, static outer tissue drops by
  `1 − exp(−TR/T1) = 0.863` between `b = 0` and `b = 15`, explaining the `~0.14` baseline `f` floor;
  see [`day2/README.md`](day2/README.md).)*

![Stage 5 analysis: b=0 mask, ADC, ADC CRLB SE, IVIM f, and P(IVIM | data)](day4/figures/analysis_overview.png)

### 5.2 Clinical Validation — 0.55 T ZEBRA Placenta DWI (`102` volumes, `4 mm` voxels, `TE = 117 / 161 / 205 ms`)

All Day 3/Day 4 quantitative model-selection, QC, and segmentation algorithms were validated on the
real 0.55 T ZEBRA placental dataset (`12` b-values `0–1000 s/mm²`, 3 directions × 3 echo times) and
packaged for standalone headless execution in [`day4/qc-segmentation/qc_and_segment.py`](day4/qc-segmentation/qc_and_segment.py).

#### Day 3: 4-Model Joint T2*–IVIM Showdown & Diagnostics (Slice 11, `n = 833` placenta voxels)

| Model | Runtime | Median `f` (IQR) | Median `T2*` (ms) | Median `Dt` (`mm²/s`) | Med RSS | 4-Model BIC | 4-Model AICc |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1c T2*–ADC (`k=2`) | — | — | `150.0` (mean) | `0.00491` (ADC) | `0.2122` | `9.5%` | `6.5%` |
| **3p Shared-T2* IVIM (`k=3`, fixed `Dp=0.02875`)** | **`16.8 s`** | **`0.282` (`0.217`)** | **`160.3` (`43.2`)** | **`0.00230` (`5.7e-4`)** | **`0.0686`** | **`33.6%`** | **`25.6%`** |
| 4p Fixed-`Dp` Dual-T2* (`k=4`) | `28.9 s` | `0.291` (`0.206`) | `190.2` / `154.7` | `0.00225` (`5.6e-4`) | `0.0654` | `6.4%` | `7.8%` |
| 5p Full T2*–IVIM (`k=5`) | `~65 s` | `0.401` (`0.188`) | `200.2` / `149.3` | `0.00190` (`6.4e-4`) | `0.0491` | `50.5%` | `60.1%` |

- **Model tradeoff & CRLB identifiability:** `90.5%` of voxels reject 1c T2*–ADC (which inflates ADC to
  `0.00491 mm²/s`). While unconstrained `5p` achieves the lowest local RSS (`50.5%` BIC), freeing `Dp`
  induces strong `f`–`Dp` collinearity (`median Δf = f_5p − f_4p = +0.083`). `4p` is strictly dominated
  (`6.4%` BIC) because `T2*,p` has an `84.3%` median CRLB relative SE (`49.4–204.0%` IQR). **3p
  Shared-T2* IVIM** beats `5p` in `45.4%` of voxels head-to-head by BIC, runs `~4×` faster (`16.8 s`),
  and yields tight CRLB relative SEs (`T2*: 8.3%`, `Dt: 11.4%`, `f: 14.1%`).
- **Noise-floor & spatial-gradient audits:** Direction-averaged fit residuals yield effective SNR
  `21.9` (IQR `15.2–29.1`, confirming `SNR ≈ 20`), whereas raw patch MP-PCA (`5×5×3 × 102`) produces an
  unphysical `SNR = 179.7` (`rank = 70/102`). Rim-vs.-core Mann–Whitney U tests (BH-FDR + Cliff's `δ`)
  on `3p` maps show uniform `Dt` (`0.00225` vs. `0.00228 mm²/s`, `q_BH = 0.878`, `δ = −0.006`), higher
  `f` in the core (`0.307` vs. `0.266`, `q_BH = 1.33 × 10⁻³`, `δ = −0.133`), and longer `T2*` at the
  rim (`164.6` vs. `155.8 ms`, `q_BH = 9.94 × 10⁻⁹`, `δ = +0.237`).

#### Day 4: Volume QC, Unsupervised Segmentation Benchmark & Multi-TE MD (`day4/qc-segmentation/qc_and_segment.py`)

- **Combined Volume QC (`3/4` planted faults caught):** Tuned DTIPlayground (`dmriprep -t 1`, abdominal
  interlace thresholds `3.0°` / `5.0 mm`) flagged `7` volumes (`4, 7, 10, 52, 55, 58, 93`, catching
  `2/4` planted faults). Adding the background Rayleigh noise check (`~binary_dilation(body, 2)`,
  `> 1.5×` shell median) caught **volume 20** (`b = 30, TE = 205 ms`, `bg_std = 30.29`, `2.88×` shell
  median) with zero added false alarms → **`8` flagged (`4, 7, 10, 20, 52, 55, 58, 93`; `5` intact)**,
  `bg_noise_sigma_median = 15.92` (`std / 0.655`). Only localized slices 26–28 dropout in volume 79
  (`b = 500, TE = 161 ms`) remained uncaught.
- **Tensor Rank & Analytical Uncertainty:** `tensor_design_rank = 4`, `fa_valid = false` (3 gradient
  directions identify MD, not FA). Placental MD at `TE117` is **`2.852 × 10⁻³ mm²/s`** with analytical
  rank-4 CRLB SE **`0.164 × 10⁻³ mm²/s`** (`~5.8%` relative SE) and median `t2_ratio = 0.5885`.
- **Multi-TE MD (after QC including volume 20):** `TE117`: mean `2.852`, median `2.646`, IQR `0.826`;
  `TE161`: mean `2.741`, median `2.616`, IQR `0.754`; `TE205`: mean `2.589`, median `2.539`, IQR
  `0.728` (`× 10⁻³ mm²/s`), consistent with faster-decaying short-`T2*` compartments or progressive
  weighting toward slower-diffusing tissue at longer TE.
- **Unsupervised Segmentation Benchmark (vs. `625.3 ml` expert reference):**

| Method | Volume (`ml`) | Dice | MSD (`mm`) | HD95 (`mm`) |
|---|---:|---:|---:|---:|
| Euclidean baseline | `827` | `0.649` | `6.0` | `15.0` |
| Bright-ROI GMM (8) + IVIM | `653` | `0.656` | `6.1` | `15.0` |
| 3D Chan-Vese (affinity) | `1005` | `0.637` | `8.0` | `17.9` |
| 3D Snake (MGAC smooth) | `1329` | `0.582` | `10.6` | `20.8` |
| 3D Snake (MGAC trim) | `0` | `0.000` | — | — |
| Random Walker v2 (3D) | `733.0` | `0.674` | `5.4` | `13.3` |
| **Random Walker + IVIM (4D — winner)** | **`734`** | **`0.675`** | **`5.4`** | **`13.3`** |

- **Reference-free stability & cue ablation:** `n_components = 1`, `volume = 733–734 ml` (within
  `200–1500 ml`), `segmentation_ok = True`; RW v2 stability Dice `= 0.946` vs. DTIPlayground MD
  (`691 ml`), `0.960` vs. no QC (`786 ml`), `0.963` vs. undamaged (`785 ml`), `min_stability_dice =
  0.946 >= 0.85`. Diffusion cue ablation confirmed MD (`733 ml`, Dice `0.674`) outperformed MSK
  (`941 ml`, Dice `0.664`, `1%` non-physical MSK outside `[−3/7, 10]` inside mask vs. `16%` rest of
  body) and no diffusion map (`940 ml`, Dice `0.665`). The headless module `qc_and_segment()` ran in
  `106 s` with `dmriprep -t 1` and achieved `1.000` Dice agreement with the notebook mask.
