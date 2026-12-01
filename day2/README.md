# Day 2: simulation and reconstruction

Our Day 1 sequence simulated with KomaMRI on the placenta phantom of the hands-on, and reconstructed
with our own EPI reconstruction: ramp-sampling regridding, navigator-based Nyquist ghost correction,
zero-filled partial Fourier.

| File | |
|---|---|
| `simulation/simulate.jl` | **stage 2**: `sequence.seq` → `raw.mrd`, without KomaUI (~3 min with full motion) |
| `reconstruction/recon.py` | **stage 3**: `raw.mrd` + `sequence.seq` → `dwi.nii.gz` (~5 s) |
| `simulation/day2_dwi_epi_simulation.ipynb` | the hands-on's Tasks 1–4, with our sequence |
| `reconstruction/day2_dwi_epi_reconstruction.ipynb` | the hands-on's reconstruction notebook (BART), as given |
| `figures/` | the images below |

```bash
# stage 2 (julia environment of the image)
julia --project=/opt/julia/env day2/simulation/simulate.jl --seq output/sequence.seq --bvals output/bvals \
      --out output/raw.mrd [--motion full|flow|flow_breathing|flow_kicks] [--b0 100]
# stage 3
python day2/reconstruction/recon.py --raw output/raw.mrd --seq output/sequence.seq \
       --bvals output/bvals --bvecs output/bvecs --out output/dwi.nii.gz [--png overview.png] [--no-nav]
```

## Simulation

**Phantom.** The 2D placenta of the hands-on (Zenodo record 24591782, after Hutchinson et al. 2025):
50 000 spins in the intervillous space (IVS) carrying periodic maternal blood flow, and 15 295 spins of
static outer tissue (T1 = 1.51 s). `simulate.jl` downloads the phantom and the hands-on's
`phantom-utils` the way its `setup.jl` does, if they are not there yet.

**Motion (pipeline default: `full`).**

- *Flow* in the IVS, as in the phantom.
- *Breathing*, 12/min, 5 mm along −y, periodic. Our volumes are acquired 3 s apart, so each one sees
  a different phase of the breath: shifts of about 0, 4.5, 1.7, 1.7, 4.5, 0 and 4.5 mm for volumes 0–6.
- *Three fetal kicks* (Gaussian, 7–9 mm, 0.4 s). The hands-on's kick times (0.8, 2.1 and 4.3 s) fall
  between our volumes, which are acquired in ~70 ms every 3 s, so they would have no effect. We place
  each kick on the centre of a volume, computed from the ADC times of the sequence: volumes 2, 4 and 6
  (b = 30, 180, 350).
- Optional linear *B0* off-resonance on the outer tissue (`--b0`, ±100 Hz at the edges in the
  notebook), about 5 pixels (9 mm) of EPI shift along y at the edges.

The whole 21 s sequence is simulated in one run, so every volume sees its own motion state.
KomaMRI runs on one thread: motion on a spin range fails with several threads in this version
(JuliaHealth/KomaMRI.jl#980, also forced by the hands-on's `setup.jl`).

**`raw.mrd`.** One acquisition per ADC readout: 7 volumes × (3 navigators + 48 lines) × 140 samples,
one coil. KomaMRI fills `idx.repetition` from the sequence's `REP` label and flags the navigators
`ACQ_IS_NAVIGATION_DATA` from its `NAV` label. `simulate.jl` fills `idx.kspace_encode_step_1` from
the ky of the sequence (lines 0–47; 48–63 are the partial-Fourier edge) and checks that every volume
holds each line once. **The navigators stay in the file**, flagged, at line 32 (ky = 0): the
reconstruction uses them, and readers that only want image lines skip that flag.

### Simulated datasets (hands-on Task 2 and 4)

All with the 7 b-values of Day 1; simulated on an Apple M-series CPU, one thread.

| File | Motion | Simulation time |
|---|---|---|
| `flow_only_7vol.mrd` | flow | 45 s |
| `flow_breathing_7vol.mrd` | flow + breathing | 50 s |
| `flow_kicks_7vol.mrd` | flow + kicks on volumes 2, 4, 6 | not recorded |
| `full_motion_7vol.mrd` | flow + breathing + kicks (pipeline default) | 169 s |
| `full_motion_b0_7vol.mrd` | full motion + B0 ±100 Hz on the outer tissue | 172 s |
| `flow_only_hwdelay3us_7vol.mrd` | flow, sequence with every ADC 3 µs early (hardware delay), counters of the ideal sequence | 48 s |

The raw files are not in the repository (`raw_exports/` is ignored); `simulate.jl` makes them again.

### Signal attenuation in high-flow regions (Task 3)

As in KomaMRI's diffusion tutorial, without an image: three groups of spins simulated alone, and the
magnitude of the k-space centre (kx = 0 on the ky = 0 imaging line) of each volume, E(b) = |S(b)| / |S(0)|.
Flow speed per IVS spin from its flow path.

| b [s/mm²] | 0 | 15 | 30 | 120 | 180 | 250 | 350 |
|---|---|---|---|---|---|---|---|
| IVS, fastest 5 % | 1.0 | 0.34 | 0.25 | 0.15 | 0.085 | 0.052 | 0.027 |
| IVS, slowest 20 % | 1.0 | 0.82 | 0.82 | 0.80 | 0.78 | 0.77 | 0.76 |
| outer tissue (static) | 1.0 | 0.86 | 0.86 | 0.86 | 0.86 | 0.86 | 0.86 |

Fast-flowing blood loses two thirds of its signal already at b = 15 and almost all of it by b = 350,
the pseudo-diffusion of IVIM; slow spins lose about 10 % beyond the common drop.

**Finding: our sequence has no steady state in volume 0.** The static tissue should stay at 1.0, but
drops to 0.86 after the first volume and then stays constant. That is 1 − exp(−TR/T1) = 0.863 for
TR = 3 s and T1 = 1.51 s: volume 0 starts from full magnetisation, the others from partial recovery,
so the b = 0 volume is ~16 % too bright. Uncorrected, the static tissue would show an IVIM perfusion
fraction of ~0.14 and a mono-exponential ADC of ~0.2 × 10⁻³ mm²/s. The fix, one dummy volume (RF and
gradients without ADC) before volume 0 in `day1/build_sequence.py`, is planned before Day 4. The phantom
models flow but no Brownian diffusion, so in this phantom all attenuation comes from flow.

## Reconstruction

`recon.py`, per volume (`idx.repetition`):

1. **Ramp-sampling correction.** The k-space position of every sample comes from the trajectory of
   `sequence.seq` (pypulseq); each line is interpolated (cubic) onto a uniform kx grid of 128 points.
2. **Nyquist ghost correction from the volume's own 3 navigators.** In hybrid space (x, line), the phase
   difference between the reverse readouts (navigators 1 and 3, averaged, which cancels changes linear
   in time) and the forward one is fitted as φ₀ + φ₁·x and removed from the reverse imaging lines.
3. **Partial Fourier by zero filling**, as the contract asks: lines placed by `idx.kspace_encode_step_1`,
   lines 48–63 stay zero.
4. 2D inverse FFT, magnitude → NIfTI 128 × 64 × 1 × 7, 1.875 × 1.875 × 3 mm, volumes in `bvals` order.

It stops with an error if the raw data do not belong to the sequence, if the navigator flags differ from
the `NAV` labels, or if the line counters do not match the trajectory.

**Hardware delay (Task 4).** Simulated with every ADC 3 µs early, reconstructed with the ideal sequence:

| | background / object | NRMSE vs. no delay |
|---|---|---|
| no delay | 0.030 | – |
| 3 µs, no ghost correction | 0.641 | 0.82 |
| 3 µs, navigator correction | 0.043 | 0.05 |

The navigators measure φ₁ = −0.077 rad/pixel and φ₀ ≈ 0 in every volume: a pure timing delay gives a
linear phase only.

**Cross-check with the hands-on's method.** The same two files, exported with the hands-on's
`preparation/export_koma.jl` and fitted with its b = 0 entropy minimisation (`epi_recon.fit_b0`):
delay 0.00 µs for flow only and 3.26 µs for the 3 µs file (even–odd phase ≤ 0.002 rad). Our navigator
slope corresponds to about 3.2 µs: two independent methods, the same delay. (The hands-on's fit needed one
fix for KomaMRI exports: the exported gradient knot times step back by ~1e-15 s at four block
boundaries, which `gradient_integral` rejects; `np.maximum.accumulate` on `gx_time_s` removes it.)

![N/2 ghost from a 3 µs hardware delay, without and with navigator correction](figures/ghost_hwdelay3us.png)

**Pipeline output** (full motion): breathing shifts between volumes, the kicks on volumes 2, 4 and 6
(clearest at b = 350), the flow regions darkening with b, no ghosts.

![dwi.nii.gz of the pipeline, all volumes](figures/dwi_overview_full_motion.png)

Flow only, and full motion with B0 off-resonance:

![flow only](figures/flow_only.png)
![full motion and B0](figures/full_motion_b0.png)

## Limitations and next steps

- **Steady state**: dummy volume before Day 4 (above).
- **Partial Fourier** is zero-filled, as the contract asks, which blurs along y; homodyne or POCS
  (hands-on notebook) would recover detail.
- **Runtime**: the kicks dominate (169 s vs. 50 s without). Compiling the motion over the sequence's
  21 s (`compile_motion` of phantom-utils) may be faster, at a cost in memory; to be measured.

## Credits

- Phantom and `phantom-utils`: hands-on by Pablo Villacorta-Aylagas and Carlos Castillo-Passi,
  [Zenodo 24591782](https://zenodo.org/records/24591782); phantom after Hutchinson GJ et al., *Magn Reson
  Med* 2025; 93: 1629–1641, [doi:10.1002/mrm.30379](https://doi.org/10.1002/mrm.30379).
- [KomaMRI.jl](https://github.com/JuliaHealth/KomaMRI.jl).
- `recon.py` builds on the EPI reconstruction of the Day 1 Pulseq hands-on
  (`tools/simulation/recon_epi_rs.py`, [pulseq/MRI_together_2026_pypulseq](https://github.com/pulseq/MRI_together_2026_pypulseq), MIT).
- Reconstruction hands-on and notebook: Mengye Lyu.
