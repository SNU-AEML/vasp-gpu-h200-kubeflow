#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
#
# Create 2-, 4-, 6- and 8-GPU notebooks (gpu2, gpu4, gpu6, gpu8) and an extra 2-GPU notebook (add2) in the
# STOPPED state (annotation kubeflow-resource-stopped). Afterwards, start only the size you need from the web console.
# This is how we switched from fixed per-person allocations to demand-based sharing of one 8-GPU server:
# members stop the notebook they hold and start a different size instead of re-creating notebooks.
#
# Usage:  bash presets.sh <project> <volume-name> <registry>/vasp-image:v1
#   <project>     : the <project> part of namespace p-<project> (naming rule of the platform we used; edit the
#                   namespace line below if yours differs)
#   <volume-name> : ReadWriteMany persistent volume mounted as the notebook home (/home/irteam); create it first
#   image         : image built from env/Dockerfile and pushed to your registry
# Before use
#   - Replace <your-gpu-zone> below with the GPU zone of your allocation (delete the line on clusters without zones)
#   - Create the image pull secret (type docker-registry, name registry-secret) in the namespace
#   - If ~/.kube/<project>.yaml exists it is used as KUBECONFIG (never commit kubeconfig files)
# Sizing per GPU: 14 CPUs, 48Gi memory request / 220Gi limit, 8Gi /dev/shm
# If a notebook with the same name exists, kubectl reports AlreadyExists for that one and continues.
PROJ=$1; PVC=$2; IMG=$3
[ -f $HOME/.kube/$PROJ.yaml ] && export KUBECONFIG=$HOME/.kube/$PROJ.yaml
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
for P in gpu2:2 gpu4:4 gpu6:6 gpu8:8 add2:2; do
NAME=${P%%:*}; G=${P##*:}
cat <<EOF | kubectl create -f -
apiVersion: kubeflow.org/v1
kind: Notebook
metadata:
  name: ${NAME}
  namespace: p-${PROJ}
  annotations:
    mlx.navercorp.com/zone: "<your-gpu-zone>"
    kubeflow-resource-stopped: "${NOW}"
spec:
  template:
    spec:
      imagePullSecrets:
        - name: registry-secret
      containers:
        - name: ${NAME}
          image: ${IMG}
          resources:
            requests:
              cpu: "$((14*G))"
              memory: $((48*G))Gi
              nvidia.com/gpu: "${G}"
            limits:
              cpu: "$((14*G))"
              memory: $((220*G))Gi
              nvidia.com/gpu: "${G}"
          volumeMounts:
            - mountPath: /home/irteam
              name: vasp-data
            - mountPath: /dev/shm
              name: dshm
      volumes:
        - name: vasp-data
          persistentVolumeClaim:
            claimName: ${PVC}
        - name: dshm
          emptyDir:
            medium: Memory
            sizeLimit: $((8*G))Gi
EOF
done
kubectl get notebook -n p-${PROJ}
