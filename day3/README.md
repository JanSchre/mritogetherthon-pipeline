# Day 3: Postprocessing and 0.55 T Model Comparison

## Files
- `postprocess.py`: Stage 4 script. Reads `dwi.nii.gz`, `bvals`, `bvecs` and writes corrected `dwi.nii.gz` (`128 x 64 x 1 x 7`, `float32`). Translations do not change `bvecs`.
- `moco-phantom/moco_phantom_Reb.ipynb`, `moco_helpers.py`: Rebekka's motion correction tests (MI vs. phase correlation).
- `ivim-denoise-fit/ivim_denoise_fit_Reb.ipynb`: Rebekka's denoising tests (NLM, TV, masked Gaussian) and segmented IVIM fit.
- `process-055T/process_data_Reb.ipynb`, `process_data_ZS.ipynb`: T2*-ADC and T2*-IVIM fits, 4-model comparison, CRLB checks, and noise tests on 0.55 T ZEBRA data.
- `figures/postprocess_overview.png`: Stage 4 before/after plot from `./run_pipeline.sh`.

## Methods: Chosen vs. Rejected (`postprocess.py`)

### Motion Correction
| Method | Status | Reason |
|---|---|---|
| 2-pass gradient-magnitude phase correlation (`grad-pc`, `upsample=20`, `min_conf=0.02`) | Chosen (default) | Uses normalized edge maps so signal drop at high b-values does not skew shifts. Combines Rebekka's `pc_dy` with `grad_mag`. |
| Intensity phase correlation (`--moco-method pc`) | CLI option | More sensitive to contrast drop between b = 0 and high b. |
| SimpleITK Mattes MI (`--moco-method mi`) | CLI option | More scatter under changing b-values in `moco_phantom_Reb.ipynb`. |
| Non-rigid warping | Rejected | Can distort IVIM/ADC decay curves on 7-volume 2D data. |

### Denoising and Noise Estimation
| Method | Status | Reason |
|---|---|---|
| Non-Local Means (`nlm`, `patch_size=3`, `patch_distance=4`, `h = 0.8 * sigma_bg / S_max`) | Chosen (default) | Scaled by background Rayleigh noise (`median(std_bg) / 0.655`) inside the b = 0 mask. Leaves air untouched for Stage 5 QC. Keeps 99.4% edge signal with <0.1% mean-curve bias. |
| Chambolle TV (`--denoise tv`) | CLI option | Smooths borders more (95.2% edge retention). |
| Masked Gaussian (`--denoise masked-gauss`) | CLI option | Blurs internal septa more than NLM. |
| MP-PCA | Rejected | With our patch geometry it reported SNR 179.7 (rank 70/102) against a true residual SNR of ~21.9: on a single slice the patch holds too few voxels for the number of volumes. We used NLM rather than retune the patch, as NLM needs no rank assumption. |

## Stage 4 Live Run (`./run_pipeline.sh`)
- Output: `128 x 64 x 1 x 7`, 2,967 mask voxels (`moco = grad-pc`, `denoise = nlm`).
- Recovered `dy` shifts (`b = 0, 15, 30, 120, 180, 250, 350`): `+0.00, +4.41, +1.97, +1.69, +4.97, +0.00, +5.34 mm` (`dx = +0.09 mm` on vol 4). Matches the simulated breathing cycle (`0, 4.5, 1.7, 1.7, 4.5, 0, 4.5 mm`) plus kicks on vols 2, 4, and 6.

![Stage 4 postprocessing overview](figures/postprocess_overview.png)

## 0.55 T ZEBRA Model Comparison (`process_data_ZS.ipynb`, Slice 11, n = 833)

| Model | Runtime | Med `f` (IQR) | Med `T2*` (ms) | Med `Dt` (`mm^2/s`) | Med RSS | BIC | AICc |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1c T2*-ADC (`k=2`) | - | - | 150.0 (mean) | 0.00491 | 0.2122 | 9.5% | 6.5% |
| 3p Shared-T2* IVIM (`k=3`, `Dp=0.02875`) | 16.8 s | 0.282 (0.217) | 160.3 (43.2) | 0.00230 (5.7e-4) | 0.0686 | 33.6% | 25.6% |
| 4p Dual-T2* (`k=4`) | 28.9 s | 0.291 (0.206) | 190.2 / 154.7 | 0.00225 (5.6e-4) | 0.0654 | 6.4% | 7.8% |
| 5p Full T2*-IVIM (`k=5`) | ~65 s | 0.401 (0.188) | 200.2 / 149.3 | 0.00190 (6.4e-4) | 0.0491 | 50.5% | 60.1% |

- 90.5% of voxels reject 1c T2*-ADC. `4p` has poor `T2*,p` identifiability (84.3% CRLB SE). `5p` has `f`-`Dp` collinearity (median `df = +0.083`). `3p` runs ~4x faster, beats `5p` in 45.4% of voxels by BIC, and gives tighter CRLB SEs (`T2*` 8.3%, `Dt` 11.4%, `f` 14.1%).
- Rim vs. core (Mann-Whitney U, BH-FDR, Cliff's delta): uniform `Dt` (`0.00225` vs. `0.00228`, `q = 0.878`), higher core `f` (`0.307` vs. `0.266`, `q = 1.33e-3`, `delta = -0.133`), longer rim `T2*` (`164.6` vs. `155.8 ms`, `q = 9.94e-9`, `delta = +0.237`).
