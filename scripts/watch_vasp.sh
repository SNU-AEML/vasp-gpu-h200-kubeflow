#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
#
# qstat-like view of the VASP jobs running on the GPUs of this notebook.
# Use:  source watch_vasp.sh   (or paste into ~/.bashrc), then type:  qe
# Columns: PID, working folder name, elapsed time, GPU memory of the process, utilisation of all GPUs (%)
alias qe='watch_vasp'
watch_vasp() {
  echo "------------------------------------------------------------"
  printf "%-8s %-20s %-8s %-10s %-6s\n" "PID" "DIR" "ELAPSED" "GPU_MEM" "GPU%"
  echo "------------------------------------------------------------"
  gpu_pids=$(nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader,nounits 2>/dev/null | grep -v "^$")
  if [ -z "$gpu_pids" ]; then
    echo "  No VASP jobs running"
  else
    echo "$gpu_pids" | while IFS=',' read -r pid gpu_mem; do
      pid=$(echo $pid | tr -d ' ')
      gpu_mem=$(echo $gpu_mem | tr -d ' ')
      elapsed=$(ps -o etime= -p $pid 2>/dev/null | tr -d ' ')
      dir=$(ls -l /proc/$pid/cwd 2>/dev/null | awk '{print $NF}' | xargs basename 2>/dev/null)
      gpu_util=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | paste -sd ',')
      printf "%-8s %-20s %-8s %-10s %-6s\n" "$pid" "$dir" "$elapsed" "${gpu_mem}MiB" "${gpu_util}%"
    done
  fi
  echo "------------------------------------------------------------"
}
