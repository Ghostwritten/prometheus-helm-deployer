# Quick Start Guide

## Prerequisites

- Access to a Kubernetes or OpenShift cluster
- `kubectl` or `oc` (scripts can install them if missing)
- Helm 3.x (scripts can install it if missing)
- For offline install: run `download.sh` first to fetch offline media

## Environment Variables

### Required

```bash
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
```

### Optional

If you do not set `PROM_CHART_VERSION` or `--chart-version`, download and install use the **latest chart version** from the repository.

```bash
export PLATFORM="k8s"              # or "ocp"; auto-detected if unset
export INSTALL_MODE="online"      # or "offline"
export PROM_KUBE_NAMESPACE="prometheus"  # default: prometheus
export PROM_CHART_VERSION=""             # omit to use latest
export LOG_LEVEL="INFO"            # DEBUG, INFO, WARN, ERROR
```

## Installation Scenarios

### Scenario 1: K8s online install

```bash
# 1. Set environment variables
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
export PLATFORM=k8s

# 2. Run install script
./scripts/install.sh
```

### Scenario 2: K8s offline install

```bash
# Step 1: On a machine with network, download offline media
./scripts/download.sh --chart-version 79.8.2 --pack

# Step 2: Transfer the offline-media directory to the target machine

# Step 3: On the target machine, load images
./scripts/load-images.sh --images-dir ./offline-media/images

# Step 4: Set environment variables and install
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
export PLATFORM=k8s
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz

./scripts/install.sh --offline
```

### Scenario 2a: K8s offline install with private registry

```bash
# Steps 1-2: Same as above

# Step 3: Load images and push to private registry
./scripts/load-images.sh --images-dir ./offline-media/images \
  --registry registry.example.com:5000 --push

# Step 4: Set environment variables (including registry) and install
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
export PLATFORM=k8s
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz
export PROM_IMAGE_REGISTRY="registry.example.com:5000"  # private registry

./scripts/install.sh --offline
```

### Scenario 3: OCP online install

```bash
export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
export PROM_STORAGECLASS_NAME="gp3"
export PROM_PVC_SIZE_G="20"
export PLATFORM=ocp

./scripts/install.sh
```

### Scenario 4: OCP offline install

```bash
# Step 1: Download offline media (on a machine with network)
./scripts/download.sh --chart-version 79.8.2

# Step 2: Transfer and load images
./scripts/load-images.sh --images-dir ./offline-media/images

# Step 3: Install
export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
export PROM_STORAGECLASS_NAME="gp3"
export PROM_PVC_SIZE_G="20"
export PLATFORM=ocp
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz

./scripts/install.sh --offline
```

### Scenario 4a: OCP offline install with private registry

```bash
# Step 1: Download offline media (on a machine with network)
./scripts/download.sh --chart-version 79.8.2

# Step 2: Transfer and push images to private registry
./scripts/load-images.sh --images-dir ./offline-media/images \
  --registry registry.example.com:5000 --push

# Step 3: Install (set private registry)
export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
export PROM_STORAGECLASS_NAME="gp3"
export PROM_PVC_SIZE_G="20"
export PLATFORM=ocp
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz
export PROM_IMAGE_REGISTRY="registry.example.com:5000"  # private registry

./scripts/install.sh --offline
```

## Upgrade Examples

### Online upgrade

```bash
# Upgrade to latest version
./scripts/upgrade.sh

# Upgrade to a specific version
./scripts/upgrade.sh --chart-version 80.0.0
```

### Offline upgrade

```bash
# Download new version offline media first
./scripts/download.sh --chart-version 80.0.0

# Load new images
./scripts/load-images.sh --images-dir ./offline-media/images

# Run upgrade
./scripts/upgrade.sh --offline \
  --chart-dir ./offline-media/charts/kube-prometheus-stack-80.0.0.tgz
```

## Uninstall Examples

### Standard uninstall

```bash
./scripts/uninstall.sh
```

### Full uninstall (including PVCs)

```bash
# Warning: this deletes all data!
./scripts/uninstall.sh --delete-pvcs --force
```

### Uninstall but keep CRDs

```bash
./scripts/uninstall.sh --keep-crds
```

## Verify Installation

After install, verify Prometheus is running:

```bash
# Check Helm release status
helm status prometheus -n prometheus

# Check pod status
kubectl get pods -n prometheus

# Check services
kubectl get svc -n prometheus

# Access Grafana (if enabled)
kubectl port-forward -n prometheus svc/prometheus-grafana 3000:80
# Then open http://localhost:3000
# Default username: admin
# Default password: see Helm values or OCP documentation
```

## Troubleshooting

For offline install, if images are not loaded or not pushed to a private registry, set `PROM_IMAGE_REGISTRY` and ensure the cluster can reach that registry.

### Install failures

1. Check log file: `/tmp/prometheus_install-*.log`
2. Verify environment: `env | grep PROM_`
3. Check cluster: `kubectl cluster-info`
4. Verify StorageClass: `kubectl get storageclass`

### Pods not starting

1. Check pod: `kubectl describe pod -n prometheus <pod-name>`
2. Check logs: `kubectl logs -n prometheus <pod-name>`
3. Check node labels: `kubectl get nodes -l prometheus.node=enable`

### OCP-specific

1. Check SCC: `oc get scc privileged -o yaml`
2. Check PSA labels: `oc get namespace prometheus -o yaml`
3. Check events: `oc get events -n prometheus --sort-by='.lastTimestamp'`

## Common Commands

```bash
# Script help
./scripts/install.sh --help
./scripts/upgrade.sh --help
./scripts/uninstall.sh --help
./scripts/download.sh --help
./scripts/load-images.sh --help

# Preview install (no changes)
./scripts/install.sh --dry-run

# Verbose logging
export LOG_LEVEL=DEBUG
./scripts/install.sh
```

## Next Steps

- Configure Prometheus alert rules
- Set up ServiceMonitor and PodMonitor
- Configure Grafana datasources and dashboards
- Plan persistent storage and backup

For more details see [README](../README.md). For Chinese, see [QUICKSTART-CN.md](QUICKSTART-CN.md).
