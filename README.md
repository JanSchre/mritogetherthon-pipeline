# Team 16: placenta diffusion MRI, from the sequence to the analysis

Our pipeline for the [MRI TogetherThon 2026](https://mritogether.esmrmb.org/26m/), one stage a day.
The contracts of the stages are in [`stages/`](stages).

```bash
./run_pipeline.sh            # all stages, results in ./output
```

| Stage | Day | Folder | Status |
|---|---|---|---|
| sequence | 1 | [`day1`](day1) | done |
| simulation | 2 | [`day2/simulation`](day2/simulation) | done |
| reconstruction | 2 | [`day2/reconstruction`](day2/reconstruction) | done |
| postprocessing | 3 | `day3` | |
| analysis | 4 | `day4` | |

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
Nyquist ghost correction from each volume's navigators, partial Fourier by zero filling, 2D FFT →
`dwi.nii.gz` (128 × 64 × 1 × 7). With a simulated 3 µs hardware delay, the navigator correction brings
the ghost from 64 % to 4 % of the object signal (background/object; 3 % without delay).

![dwi.nii.gz of the pipeline, all volumes](day2/figures/dwi_overview_full_motion.png)

![N/2 ghost from a 3 µs hardware delay, without and with navigator correction](day2/figures/ghost_hwdelay3us.png)

## 4. Postprocessing

## 5. Analysis
