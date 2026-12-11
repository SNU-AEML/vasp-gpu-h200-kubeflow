# Setup guide: VASP 6 GPU build on a Kubeflow notebook cloud (NVIDIA H200)

Based on the lab's internal guide of April 2026, revised for public use.
Platform-specific values are written as `<...>`. On NAVER Cloud MLXP the project namespace is `p-<project>`.

Goal
- Notebook sessions are disposable: anything outside the mounted volume is lost when a notebook is stopped or deleted.
- We therefore keep the NVIDIA HPC SDK, the compiled VASP binaries, the shell environment and all calculations
  on a persistent network volume mounted as the notebook home (`/home/irteam`).
- A new notebook that mounts the same volume can run VASP immediately, with no recompilation.

Overview

| Part | Where | What |
|---|---|---|
| A1 | your PC (WSL/Linux) | kubectl and kubeconfig |
| A2 | web console or kubectl | persistent volume |
| A3 | cloud console, your PC | container registry and login |
| A4 | your PC | build the image, create the pull secret, create the notebook |
| A5 | notebook terminal | install NVIDIA HPC SDK, compile VASP, save the environment |
| B  | notebook terminal | run and monitor VASP jobs |

Before you start: create the project on the platform following its onboarding guide.

---

## Part A. One-time setup

### A1. kubectl and kubeconfig on your PC

On Windows use WSL2 (Ubuntu) with Docker available inside it.

```bash
# install kubectl
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
rm -f ./kubectl
kubectl version --client

# kubeconfig: download it from the project home of the platform ("Download Kubeconfig")
mkdir -p ~/.kube
mv <download-folder>/<project>-kubeconfig.yaml ~/.kube/config     # from WSL, Windows downloads are under /mnt/c/Users/<user>/Downloads
chmod 600 ~/.kube/config
echo "export KUBECONFIG=$HOME/.kube/config" >> ~/.bashrc
source ~/.bashrc

# check the connection
kubectl get pod
```

The kubeconfig file is a credential. Keep it out of shared folders and repositories.

### A2. Persistent volume

Check which storage is assigned to the project:

```bash
kubectl config view | grep namespace
kubectl -n <namespace> describe resourcequota
```

Create the volume in the web console (Volumes -> add) with

- storage class: the shared network storage of the project. Node-local NVMe (`local-path`) is tied to one GPU
  node and can be lost with it, so we do not use it for the home volume;
- access mode: `ReadWriteMany`, so that several notebooks can mount it.

If the quota shows the shared storage class but the console does not let you select it, create the claim with
kubectl instead (`env/pvc.yaml`):

```bash
kubectl apply -f env/pvc.yaml
kubectl get pvc -n <namespace>
```

Note: a notebook created in the web console with a stock image is enough for Python-only work, but `sudo`, `make`
and the custom image are not available there. For VASP, create the notebook as in A4.

### A3. Container registry

1. In the cloud console create an object-storage bucket, then a container registry that uses it. Note the public
   and the private endpoint of the registry.
2. Create (or look up) an API access key and secret key for your account.
3. Log in from your PC:

```bash
docker login <registry-public-endpoint>     # username = access key ID, password = secret key
```

### A4. Image, pull secret and notebook

```bash
# 1. build and push the image (needs about 30 GB of free disk space on the PC; the build takes a while)
cd env
docker build -t <registry-public-endpoint>/vasp-image:v1 .
docker push <registry-public-endpoint>/vasp-image:v1

# 2. pull secret in the project namespace (the cluster pulls through the private endpoint)
kubectl create secret docker-registry registry-secret \
  --docker-server=<registry-private-endpoint> \
  --docker-username=<access-key-id> \
  --docker-password=<secret-key> \
  -n <namespace>
kubectl get secret -n <namespace>

# 3. notebook with the custom image (fill in the <...> values in env/notebook.yaml first)
kubectl apply -f env/notebook.yaml
kubectl get pod -n <namespace> -w            # wait until Running
```

Notes
- Create custom-image notebooks with kubectl. Notebooks made in the web console could not use the private image
  (there was no place to give the pull secret).
- The web console may show "no GPU" in the configuration view of such a notebook. If the pod is `Running`
  and `nvidia-smi` lists the GPUs, the allocation is fine.
- Sizing we recommend per GPU: 14 CPUs, 48Gi memory request (220Gi limit), 8Gi `/dev/shm`.
- `env/presets.sh` creates stopped 2/4/6/8-GPU notebooks in one go. Only one of them is started at a time,
  which makes it easy to hand GPUs over between members without re-creating notebooks.
- Every later notebook must also be created this way and must mount the same volume.

### A5. NVIDIA HPC SDK and VASP on the volume (notebook terminal)

1. NVIDIA HPC SDK 25.3 (CUDA 12.8)

```bash
cd /home/irteam
wget https://developer.download.nvidia.com/hpc-sdk/25.3/nvhpc_2025_253_Linux_x86_64_cuda_12.8.tar.gz
tar -xzf nvhpc_2025_253_Linux_x86_64_cuda_12.8.tar.gz
cd nvhpc_2025_253_Linux_x86_64_cuda_12.8
sudo ./install
# when asked for the installation directory, enter /home/irteam/hpc_sdk
# (the default /opt/nvidia/hpc_sdk is inside the container and disappears on restart)
```

2. Environment

```bash
export NVHPC=/home/irteam/hpc_sdk
export NVHPC_ROOT=$NVHPC/Linux_x86_64/25.3
export PATH=$NVHPC_ROOT/compilers/bin:$PATH
export PATH=$NVHPC_ROOT/comm_libs/mpi/bin:$PATH
export LD_LIBRARY_PATH=$NVHPC_ROOT/compilers/lib:$LD_LIBRARY_PATH
export LD_LIBRARY_PATH=$NVHPC_ROOT/comm_libs/mpi/lib:$LD_LIBRARY_PATH
export LD_LIBRARY_PATH=$NVHPC_ROOT/math_libs/lib64:$LD_LIBRARY_PATH
export LD_LIBRARY_PATH=$NVHPC_ROOT/compilers/extras/qd/lib:$LD_LIBRARY_PATH
export MANPATH=$NVHPC_ROOT/compilers/man:$MANPATH

# check
which nvfortran
which mpirun
nvfortran --version
mpirun --version
```

3. VASP 6.5.1 (download `vasp.6.5.1.tgz` from the VASP portal with your license and upload it to the notebook)

```bash
cd /home/irteam
tar -xzf vasp.6.5.1.tgz
cd vasp.6.5.1
cp arch/makefile.include.nvhpc_omp_acc ./makefile.include        # OpenACC + OpenMP build for NVIDIA GPUs
sed -i 's/cc60,cc70,cc80,cuda11.8/cc90,cuda12.8/g' makefile.include          # target H100/H200 (cc90) and CUDA 12.8
sed -i 's|#NVHPC ?= /opt/nvidia/hpc_sdk|NVHPC ?= /home/irteam/hpc_sdk|' makefile.include
# edit makefile.include and set:   FFTW_ROOT ?= /usr       (FFTW from the image: libfftw3-dev)

make DEPS=1 -j8 all        # keep -j at or below the CPU count of the notebook; larger values failed for us
ls bin/                    # vasp_std  vasp_gam  vasp_ncl
```

If the build was started with a wrong path or setting, run `make veryclean` in the same folder and start again.

4. Save the environment on the volume, so that every new notebook has it

```bash
cat >> /home/irteam/.bashrc << 'EOF'
export NVHPC=/home/irteam/hpc_sdk
export NVHPC_ROOT=$NVHPC/Linux_x86_64/25.3
export PATH=$NVHPC_ROOT/compilers/bin:$PATH
export PATH=$NVHPC_ROOT/comm_libs/mpi/bin:$PATH
export LD_LIBRARY_PATH=$NVHPC_ROOT/compilers/lib:$LD_LIBRARY_PATH
export LD_LIBRARY_PATH=$NVHPC_ROOT/comm_libs/mpi/lib:$LD_LIBRARY_PATH
export LD_LIBRARY_PATH=$NVHPC_ROOT/math_libs/lib64:$LD_LIBRARY_PATH
export LD_LIBRARY_PATH=$NVHPC_ROOT/compilers/extras/qd/lib:$LD_LIBRARY_PATH
export MANPATH=$NVHPC_ROOT/compilers/man:$MANPATH
export PATH=/home/irteam/vasp.6.5.1/bin:$PATH
EOF
source /home/irteam/.bashrc     # a "conda: command not found" message at this point can be ignored
```

From here on the VASP installation stays on the volume. A notebook that mounts this volume and has GPUs
assigned can run VASP without any further build step.

---

## Part B. Running VASP

### B1. A single calculation

INCAR for the GPU build: `NCORE = 1`, and a larger `NSIM` than on CPUs (16 to 32, see the benchmark in the README).

```bash
#!/bin/bash
# job.sh : one VASP calculation on one GPU
export CUDA_VISIBLE_DEVICES=0          # which GPU
export OMP_NUM_THREADS=8
export OMP_PLACES=cores
export OMP_PROC_BIND=close

VASP_BIN=/home/irteam/vasp.6.5.1/bin/vasp_std
mpirun -np 1 $VASP_BIN > out 2>&1

rm -f CHG
```

```bash
cd <calculation-folder>
nohup bash job.sh &        # without nohup the job dies when the notebook browser session ends
```

### B2. Many calculations

Use `scripts/run_vasp_gpu.sh` (independent single points or any list of folders) or
`scripts/run_vasp_gpu_relax.sh` (relaxations with convergence check and restart). Both start one VASP process per
GPU, pin it to cores of the GPU's NUMA node and pull the next folder from a shared queue, so a set of GPUs works
through a list of thousands of folders unattended. See the header of each script; a complete phonon/QHA
workflow built on them is in the companion repository `vasp-gpu-phonon-qha`.

### B3. Monitoring and stopping

```bash
ps aux | grep vasp_std | grep -v grep | grep -v defunct
top -u irteam
nvidia-smi
source scripts/watch_vasp.sh && qe      # qstat-like table: PID, folder, elapsed time, GPU memory
kill <PID>                              # stop one job
```

### B4. Python environments

The image has no conda. If you install Miniconda on the volume (`/home/irteam/miniconda3`), initialise it once and
create environments there so that they persist:

```bash
/home/irteam/miniconda3/bin/conda init bash
source ~/.bashrc
conda create -n <env> python=3.11 -y
conda activate <env>
```

---

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| HPC SDK or VASP is gone after a restart | It was installed under `/opt` or another path inside the container. Install under the mounted volume (`/home/irteam/...`) |
| `sudo`/`make` not available, image not applied | The notebook was created in the web console. Create it with `kubectl apply -f env/notebook.yaml` |
| The storage class cannot be selected in the console | Create the claim with `kubectl apply -f env/pvc.yaml` |
| The console shows no GPU for the notebook | Check `kubectl get pod` (Running) and `nvidia-smi` inside the notebook |
| `make` fails or is killed | Lower `-j` to the notebook CPU count or below; after a failed attempt run `make veryclean` |
| One VASP run occupies several GPUs | Set `CUDA_VISIBLE_DEVICES` for the job and pass it through mpirun (below) |
| A job stops when the browser tab is closed | Start it with `nohup ... &` |
| Two workers start the same folder | Use the provided scripts: they take folders from a `flock`-protected queue |

mpirun options that keep one run on its own GPU and NUMA node:

```bash
export CUDA_VISIBLE_DEVICES=<gpu-id>
mpirun -np 1 \
    --map-by numa --bind-to numa \
    --mca pml ob1 \
    --mca btl self,vader \
    --mca btl_vader_single_copy_mechanism none \
    -x CUDA_VISIBLE_DEVICES \
    $VASP_BIN > out 2>&1
```

## Security notes

- The image starts JupyterLab without a token and allows passwordless sudo. Both assume a notebook that is reachable
  only through the platform's authentication. Do not reuse these settings on an exposed server.
- Never commit kubeconfig files, registry keys or POTCAR files. `.gitignore` lists the usual candidates.
