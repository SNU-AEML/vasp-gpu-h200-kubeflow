# VASP 6 on NVIDIA H200 GPUs in a Kubeflow notebook cloud

A working recipe for running VASP 6 (OpenACC GPU port) on NVIDIA H200 nodes that are offered as
Kubeflow notebooks rather than as a batch cluster: how to build it once on a persistent volume,
how to start notebooks that can use it, and how to push thousands of calculations through several
GPUs without a scheduler.

It was written for the NAVER Cloud ML expert Platform (MLXP, Kubeflow-based), where our H200 allocation of the
"Advanced GPU Utilization Support Program" (Ministry of Science and ICT, Korea) was provided, and the
platform-specific parts are marked. The VASP build, the job scripts and the tuning results apply to any
H100/H200 node.

## Why this exists

Our DFT workflow came from a CPU cluster with a batch scheduler (`qsub`/`qstat`). The GPU allocation was a
Kubernetes notebook service instead:

- there is no queue: a notebook holds its GPUs until it is stopped, and jobs are background processes;
- everything outside the mounted volume disappears when a notebook restarts;
- a private custom image could not be selected for notebooks created in the web console, so those
  notebooks are created with `kubectl`;
- every member had to create a project volume, build an image, install the NVIDIA HPC SDK and compile VASP.

The guide and scripts here are the standard procedure we settled on so that each member could start
computing on the first day.

## Contents

| Path | What it is |
|---|---|
| [`docs/setup-guide.md`](docs/setup-guide.md) | Step-by-step guide: kubectl access, persistent volume, registry and image, notebook creation, NVIDIA HPC SDK 25.3, VASP 6.5.1 GPU build, running jobs, troubleshooting |
| `env/Dockerfile` | Notebook image (NGC PyTorch 24.05 base, build tools, Python packages). VASP and the HPC SDK live on the volume, not in the image |
| `env/pvc.yaml` | Persistent volume claim on the shared storage class |
| `env/notebook.yaml` | Kubeflow `Notebook` with the custom image and GPUs |
| `env/presets.sh` | Creates stopped 2/4/6/8-GPU notebooks so that members can switch sizes on demand |
| `scripts/run_vasp_gpu.sh` | Runs many calculation folders over several GPUs: one MPI rank per GPU, NUMA-aware core pinning, lock-based work sharing, skip-if-finished |
| `scripts/run_vasp_gpu_relax.sh` | Relaxation queue: one worker per GPU, convergence check, restart from CONTCAR, MPS and oversubscription guards |
| `scripts/watch_vasp.sh` | `qstat`-like view of running VASP jobs (`qe`) |
| `scripts/run_bench.sh` | The OpenMP-threads x NSIM benchmark behind the table below |

## Versions

| Item | Version |
|---|---|
| GPU | NVIDIA H200 (8 per server) |
| VASP | 6.5.1, `makefile.include.nvhpc_omp_acc`, `-gpu=cc90,cuda12.8` |
| Compiler / MPI | NVIDIA HPC SDK 25.3 (CUDA 12.8), bundled Open MPI |
| Base image | `nvcr.io/nvidia/pytorch:24.05-py3` |
| Notebook | Kubeflow Notebook, JupyterLab 4 |

## How we run VASP on the GPUs

- One calculation uses one GPU and one MPI rank (`mpirun -np 1`); throughput comes from running one
  calculation per GPU at the same time, not from spreading one calculation over many GPUs.
- Each job is pinned to physical cores of the NUMA node its GPU is attached to.
- `NCORE = 1` is required for the GPU build; `NSIM` and the OpenMP thread count are the two settings worth tuning.

### Tuning result (OpenMP threads x NSIM)

Elapsed time of one single-point calculation on one H200: 110-atom oxide cell (La24Zr12Ta4O70), PBE,
ENCUT 520 eV, 8 k-points, 15 SCF steps, VASP 6.5.1, 1 MPI rank. One run per setting (no repeats).

| OpenMP threads | NSIM = 16 | NSIM = 32 |
|---|---|---|
| 1 | 365.5 s | 225.3 s |
| 4 | 293.5 s | 208.4 s |
| 8 | 183.4 s | 187.7 s |
| 16 | 194.9 s | 191.3 s |

- 8 threads per job was the best setting; 16 threads gave no further gain.
- With few CPU threads a larger `NSIM` helps a lot (365.5 s -> 225.3 s at 1 thread); at 8 threads the two values are equivalent.
- The benchmark was run with `scripts/run_bench.sh` (eight cases on six GPUs, each pinned to its own cores).
- `scripts/run_vasp_gpu.sh` therefore defaults to 8 threads per job. With 14 CPUs requested per GPU
  (see `env/`), this leaves headroom on every NUMA node.

### What was produced with this setup

The DFT calculations of this project were run this way. They are registered as four datasets on KISTI DataON
(54,360 calculations and 1,290,096 ionic-step frames in total, including 24,780 phonon finite-displacement
single points; registration under review as of December 2026).

## Quick start

```bash
# 0. one-time setup (docs/setup-guide.md): kubectl + kubeconfig, volume, registry secret
docker build -t <registry>/vasp-image:v1 env && docker push <registry>/vasp-image:v1
kubectl apply -f env/pvc.yaml            # after filling in the <...> values
kubectl apply -f env/notebook.yaml

# 1. in the notebook terminal: install NVIDIA HPC SDK and compile VASP on the volume (guide, Part A step 5)

# 2. run calculations (copy the script next to the calculation folders)
DRY=1 GPUS="0 1 2 3" bash run_vasp_gpu.sh         # show the GPU/core plan
GPUS="0 1 2 3" nohup bash run_vasp_gpu.sh calc_01 calc_02 > run.log 2>&1 &   # one job per GPU; without folder arguments: every disp-*/
source watch_vasp.sh && qe                        # what is running
```

## Related repositories

- `vasp-gpu-phonon-qha`: phonon and quasi-harmonic pipeline built on the launchers of this repository
- `nequip-finetune-lammps-md`: MLIP fine-tuning, refinement cycle and LAMMPS MD

## Not included

VASP source code, binaries and POTCAR files (VASP license), the NVIDIA HPC SDK and the NGC container image
are not redistributed. You need your own VASP license. INCAR files of our production runs are not part of
this repository; the input files of the released calculations are in the DataON datasets.

## Acknowledgment

This research was supported by the "Advanced GPU Utilization Support Program" funded by the Government of the
Republic of Korea (Ministry of Science and ICT).

## License

Apache License 2.0 (see `LICENSE` and `NOTICE`).
