# Team 16: placenta diffusion MRI, from the sequence to the analysis

Our pipeline for the [MRI TogetherThon 2026](https://mritogether.esmrmb.org/26m/), one stage a day.
The contracts of the stages are in [`stages/`](stages).

```bash
./run_pipeline.sh            # all stages, results in ./output
```

| Stage | Day | Folder | Status |
|---|---|---|---|
| sequence | 1 | [`day1`](day1) | done |
| simulation | 2 | `day2` | |
| reconstruction | 2 | `day2` | |
| postprocessing | 3 | `day3` | |
| analysis | 4 | `day4` | |

## 1. Sequence

Spin-echo EPI with ramp sampling, partial Fourier 6/8 and 3 navigators; one 3 mm slice,
240 × 120 mm, 128 × 64, TE 41.1 ms, TR 3 s. Seven volumes:
b = 0, 15, 30, 120, 180, 250, 350 s/mm², chosen with TADRED for placental IVIM. Details, checks and
the reasoning in [`day1/README.md`](day1/README.md).

![sequence diagram of one volume](day1/figures/sequence.png)

## 2. Simulation

## 3. Reconstruction

## 4. Postprocessing

## 5. Analysis
