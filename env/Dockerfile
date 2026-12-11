# SPDX-License-Identifier: Apache-2.0
#
# Work image for Kubeflow notebooks on NVIDIA H200 nodes.
# - Base image: NVIDIA NGC PyTorch 24.05 (nvcr.io/nvidia/pytorch:24.05-py3). The base image is not redistributed here.
# - VASP and the NVIDIA HPC SDK are NOT part of this image. They are installed and compiled on the persistent
#   volume (the notebook home, /home/irteam) after the notebook starts; anything installed inside the image
#   file system (e.g. /opt) is lost when the notebook restarts. See docs/setup-guide.md.
# - Build and push (from this folder):
#     docker build -t <registry>/vasp-image:v1 .
#     docker push <registry>/vasp-image:v1
# - pip packages and kubectl are not version-pinned (latest at build time). Pin them if you need a reproducible image.
# - User irteam (UID 500) and home /home/irteam follow the notebook convention of the platform we used.
#   The UID must match the owner of the files on the persistent volume; change it for other clusters.
FROM nvcr.io/nvidia/pytorch:24.05-py3
RUN apt update && apt install -y \
    build-essential \
    gfortran \
    libfftw3-dev \
    libopenmpi-dev \
    openmpi-bin \
    libscalapack-mpi-dev \
    wget \
    rsync \
    curl \
    sudo \
    vim \
    htop \
    && apt clean && rm -rf /var/lib/apt/lists/*

# Add the Python packages you need here.
RUN pip install --no-cache-dir \
    pymatgen \
    ase \
    scipy \
    numpy \
    pandas \
    matplotlib \
    seaborn \
    phonopy \
    custodian \
    mp-api \
    jupyterlab-widgets \
    ipywidgets
# kubectl inside the notebook terminal (latest stable at build time)
RUN curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" && \
    install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl && \
    rm -f kubectl

RUN pip install jupyterlab==4.* notebook==7.*
# [SECURITY] Private cluster only. Passwordless sudo assumes a notebook that only its owner can reach
#   behind the platform's authentication (it is needed once, to run the NVIDIA HPC SDK installer).
#   Remove this RUN or narrow the allowed commands if you do not need it.
RUN echo "irteam ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/irteam && \
    chmod 0440 /etc/sudoers.d/irteam
ENV NB_USER=irteam
ENV NB_UID=500
RUN useradd -M -s /bin/bash -U -u ${NB_UID} ${NB_USER} \
    && mkdir -p /home/$NB_USER \
    && chown -R ${NB_USER}:${NB_USER} /home/$NB_USER
USER ${NB_USER}
WORKDIR /home/$NB_USER
# [SECURITY] Private cluster only. An empty token/password and allow_origin='*' are meant for Kubeflow,
#   where the platform's authenticating proxy sits in front of the notebook (NB_PREFIX is set by Kubeflow).
#   Never start Jupyter this way on a stand-alone server or an exposed port.
CMD ["sh", "-c", "jupyter lab --notebook-dir=/home/$NB_USER --ip=0.0.0.0 --no-browser --allow-root --port=8888 --ServerApp.token='' --ServerApp.password='' --ServerApp.allow_origin='*' --ServerApp.base_url=${NB_PREFIX}"]
