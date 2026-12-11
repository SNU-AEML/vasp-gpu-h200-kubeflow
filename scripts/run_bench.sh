#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Benchmark of OpenMP threads x NSIM for one single-point calculation on one GPU (the table in the README).
# Each case is a folder with the same POSCAR/KPOINTS/POTCAR and an INCAR that differs only in NSIM:
#   o1_n16 o1_n32 o4_n16 o4_n32 o8_n16 o8_n32 o16_n16 o16_n32      (o = OpenMP threads, n = NSIM)
# Cases run at the same time on different GPUs, each pinned to 16 cores of its own; compare "Elapsed time" in OUTCAR.
# [NOTE] The core lists below are those of our node (2 sockets; even core numbers on NUMA node 0 with GPUs 0-2,
#        odd core numbers on NUMA node 1 with GPUs 3-5). Check yours with: nvidia-smi topo -m ; lscpu
set -u
VASP=${VASP:-$HOME/vasp.6.5.1/bin/vasp_std}
export OMP_PROC_BIND=close
export OMP_STACKSIZE=2048m
export OPENBLAS_NUM_THREADS=1
export MKL_NUM_THREADS=1
ROOT=$(pwd)

# core pool per GPU, 16 cores each
CORES0="0,2,4,6,8,10,12,14,16,18,20,22,24,26,28,30"
CORES1="32,34,36,38,40,42,44,46,48,50,52,54,56,58,60,62"
CORES2="64,66,68,70,72,74,76,78,80,82,84,86,88,90,92,94"
CORES3="1,3,5,7,9,11,13,15,17,19,21,23,25,27,29,31"
CORES4="33,35,37,39,41,43,45,47,49,51,53,55,57,59,61,63"
CORES5="65,67,69,71,73,75,77,79,81,83,85,87,89,91,93,95"

run_case(){
  local d=$1 gpu=$2 omp=$3 cores=$4
  cd "$ROOT/$d" || return 1
  CUDA_VISIBLE_DEVICES=$gpu OMP_NUM_THREADS=$omp \
  taskset -c "$cores" mpirun -np 1 --bind-to none \
    --mca pml ob1 --mca btl self,vader \
    --mca btl_vader_single_copy_mechanism none \
    -x CUDA_VISIBLE_DEVICES -x OMP_NUM_THREADS -x OMP_PROC_BIND \
    -x OMP_STACKSIZE -x OPENBLAS_NUM_THREADS -x MKL_NUM_THREADS \
    "$VASP" > out 2>&1
  cd "$ROOT"
}

echo "=== batch 1 ==="
run_case o1_n16  0 1  "$CORES0" &
run_case o1_n32  1 1  "$CORES1" &
run_case o4_n16  2 4  "$CORES2" &
run_case o4_n32  3 4  "$CORES3" &
run_case o8_n16  4 8  "$CORES4" &
run_case o8_n32  5 8  "$CORES5" &
wait

echo "=== batch 2 ==="
run_case o16_n16 0 16 "$CORES0" &
run_case o16_n32 1 16 "$CORES1" &
wait
echo "=== done ==="
grep -H "Elapsed time" o*_n*/OUTCAR
