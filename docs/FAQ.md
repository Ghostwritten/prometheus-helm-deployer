# Frequently Asked Questions

This page expands on the [README](../README.md) FAQ and covers common questions for install, upgrade, uninstall, and offline/private-registry usage.

---

## Version and chart

### Which chart version is used if I don’t specify one?

The scripts use the **latest** version available from the Helm repository at run time. To pin a version:

```bash
export PROM_CHART_VERSION="79.8.2"
./scripts/install.sh
# or
./scripts/install.sh --chart-version 79.8.2
```

For offline install, the chart is whatever you downloaded with `download.sh --chart-version X.Y.Z`; set `PROM_CHART_DIR` (or use auto-detection) and optionally `PROM_CHART_VERSION` for clarity.

### How do I upgrade to a specific version?

Use `upgrade.sh` with the target version. Online: `./scripts/upgrade.sh --chart-version 80.0.0`. Offline: download the new chart and images, then run `upgrade.sh --offline --chart-dir ...`. See [Quick Start – Upgrade](QUICKSTART.md#upgrade-examples).

---

## Private image registry (offline / air-gapped)

### How do I use a private image registry for offline install?

1. On a machine with network: run `download.sh`, then `load-images.sh --registry <your-registry> --push` to push images to your registry.
2. On the target cluster: set `PROM_IMAGE_REGISTRY` to the same registry (no trailing slash), e.g. `registry.example.com:5000`.
3. Run `install.sh --offline` (and set `PROM_CHART_DIR` if needed).

This works for both Kubernetes and OpenShift. The scripts override `image.registry` for:

- prometheusOperator (including admission webhook certgen and prometheus-config-reloader)
- prometheus
- alertmanager
- grafana (and Grafana sidecar)
- prometheus-node-exporter
- kube-state-metrics

### Why do some images (e.g. prometheus-config-reloader) have an empty tag in values?

When the chart uses `tag: ""`, the image tag comes from the subchart’s **Chart.yaml `appVersion`**. For `prometheus-config-reloader`, that’s in the prometheus-operator subchart. The `download.sh` script reads that and includes the image in the offline bundle. If you need to look it up manually, check `charts/kube-prometheus-stack/charts/prometheus-operator-*/Chart.yaml` for `appVersion`; the image is `quay.io/prometheus-operator/prometheus-config-reloader:<appVersion>`.

### Grafana sidecar image – what is it and do I need to override it?

The Grafana sidecar (`quay.io/kiwigrid/k8s-sidecar`) is used for **dashboard provisioning**: it watches ConfigMaps/Secrets with a specific label and syncs dashboards into Grafana. When you set `PROM_IMAGE_REGISTRY`, the scripts also override this image’s registry so it is pulled from your private registry.

---

## Install and uninstall

### How do I uninstall but keep data (PVCs)?

Run `uninstall.sh` **without** `--delete-pvcs`. PVCs in the namespace will remain. Use `--delete-pvcs --force` only when you intend to remove all data.

### Where are install logs stored?

Under `/tmp/`, with names like `prometheus_install-*.log` (timestamped). Check `LOG_LEVEL` (e.g. `DEBUG`) for more detail.

### Install fails with “StorageClass not found”

Ensure `PROM_STORAGECLASS_NAME` matches a StorageClass that exists in the cluster: `kubectl get storageclass`. Use a name that exists (e.g. `standard`, `gp3`, or your cluster’s default).

### Pods stuck in ImagePullBackOff (offline)

- Confirm images were loaded on the nodes (or pushed to a registry and nodes can pull from it).
- If using a private registry, set `PROM_IMAGE_REGISTRY` to that registry (no trailing slash) and ensure the cluster can reach it (imagePullSecrets or cluster-wide config as needed).

---

## OpenShift (OCP)

### Do I need to set PLATFORM for OpenShift?

The scripts try to auto-detect OCP (e.g. by checking for `oc` and cluster API). You can force it with `export PLATFORM=ocp` or `--platform ocp`.

### OCP: SCC / PSA or permission errors

The install flow may add SCC and namespace labels. If you see permission or PSA-related errors, check:

- `oc get scc privileged -o yaml`
- `oc get namespace prometheus -o yaml` (labels)
- `oc get events -n prometheus --sort-by='.lastTimestamp'`

Adjust SCC/PSA or namespace labels as required by your cluster policy.

---

## Resumable download and checksums

### Does download.sh support resumable or skip-if-done downloads?

Yes. Use `--resume` (default) so that existing chart and image files are skipped when their checksums match. Use `--force` to re-download and overwrite. See `./scripts/download.sh --help`.

### Where are checksums stored?

After download, `download.sh` can write `manifests/checksums.txt` and `images/checksums.txt`. The verify step uses these to ensure integrity before using the offline bundle.

---

For step-by-step examples, see [Quick Start](QUICKSTART.md) and [Quick Start (中文)](QUICKSTART-CN.md). For contribution guidelines, see [CONTRIBUTING](CONTRIBUTING.md).
