# Prometheus Helm 部署工具集

本文档为中文版，英文版见 [README](../README.md)。

一个完整的 Prometheus 部署工具集，支持在 Kubernetes 和 OpenShift 环境中进行在线或离线安装、升级和卸载。

## 功能特性

- ✅ **多平台支持**：支持 Kubernetes (K8s) 和 OpenShift (OCP)
- ✅ **在线/离线安装**：支持从 Helm 仓库在线安装或使用离线媒体包安装
- ✅ **完整生命周期管理**：安装、升级、卸载、镜像加载
- ✅ **自动化工具安装**：自动检测并安装 kubectl、helm、oc 等工具
- ✅ **详细日志记录**：所有操作都有完整的日志记录
- ✅ **错误处理和回滚**：完善的错误处理和失败回滚机制

## 项目结构

```
prometheus-helm-deployer/
├── scripts/
│   ├── install.sh          # 统一安装脚本
│   ├── uninstall.sh        # 卸载脚本
│   ├── upgrade.sh          # 升级脚本
│   ├── download.sh         # 下载离线媒体
│   └── load-images.sh      # 加载镜像脚本
├── docs/
│   ├── README-CN.md        # 本文档（中文）
│   ├── QUICKSTART.md       # 快速开始（英文）
│   └── QUICKSTART-CN.md    # 快速开始（中文）
├── offline-media/          # 离线媒体目录（由 download.sh 生成）
│   ├── charts/             # Helm charts
│   ├── images/             # Docker 镜像
│   └── manifests/          # 清单文件
├── README.md               # 项目说明（英文）
└── LICENSE                 # MIT 许可证
```

## 快速开始

详细步骤见 [Quick Start (EN)](QUICKSTART.md) / [快速开始（中文）](QUICKSTART-CN.md)。

### 前置要求

- Kubernetes 或 OpenShift 集群访问权限
- kubectl 或 oc 命令（脚本可自动安装）
- Helm 3.x（脚本可自动安装）
- 对于离线安装：需要先运行 `download.sh` 下载离线媒体

### 环境变量

可将根目录 [.env.example](../.env.example) 复制为 `.env` 并修改后执行 `source .env`（或逐个 export）。

#### 必需的环境变量

- `PROM_NODE_NAMES`: 节点名称列表，逗号分隔
  ```bash
  export PROM_NODE_NAMES="node1,node2,node3"
  ```

- `PROM_STORAGECLASS_NAME`: StorageClass 名称
  ```bash
  export PROM_STORAGECLASS_NAME="standard"
  ```

- `PROM_PVC_SIZE_G`: PVC 大小（GB）
  ```bash
  export PROM_PVC_SIZE_G="30"
  ```

#### 可选的环境变量

不指定 `PROM_CHART_VERSION` 或 `--chart-version` 时，下载与安装均使用**仓库当前最新版本**。

- `PLATFORM`: 平台类型，`k8s` 或 `ocp`（默认自动检测）
- `INSTALL_MODE`: 安装模式，`online` 或 `offline`（默认 `online`）
- `PROM_KUBE_NAMESPACE`: 命名空间（默认 `prometheus`）
- `PROM_CHART_VERSION`: Chart 版本（不指定则使用仓库当前最新版本）
- `PROM_CHART_DIR`: 离线模式下的 chart 目录路径
- `PROM_IMAGE_REGISTRY`: 私有镜像仓库地址（用于在线和离线模式）
  - 设置后，所有组件的镜像将从该私有仓库拉取
  - 格式：`registry.example.com:5000`（不需要尾部斜杠）
  - 适用于 K8s 和 OCP 模式
- `LOG_LEVEL`: 日志级别，`DEBUG`, `INFO`, `WARN`, `ERROR`（默认 `INFO`）

### 安装示例

#### K8s 在线安装

```bash
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
export PLATFORM=k8s
export INSTALL_MODE=online

./scripts/install.sh
```

#### K8s 离线安装

```bash
# 1. 先下载离线媒体（在有网络的机器上）
./scripts/download.sh --chart-version 79.8.2

# 2. 将 offline-media 目录传输到目标机器

# 3. 加载镜像（可选：推送到私有仓库）
./scripts/load-images.sh --images-dir ./offline-media/images
# 或推送到私有仓库
./scripts/load-images.sh --images-dir ./offline-media/images \
  --registry registry.example.com:5000 --push

# 4. 安装（如果使用私有仓库，设置 PROM_IMAGE_REGISTRY）
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
export PLATFORM=k8s
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz
# 如果镜像已推送到私有仓库，设置此变量
export PROM_IMAGE_REGISTRY="registry.example.com:5000"

./scripts/install.sh
```

#### OCP 在线安装

```bash
export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
export PROM_STORAGECLASS_NAME="gp3"
export PROM_PVC_SIZE_G="20"
export PLATFORM=ocp
export INSTALL_MODE=online

./scripts/install.sh
```

#### OCP 离线安装

```bash
# 1. 下载离线媒体
./scripts/download.sh --chart-version 79.8.2

# 2. 传输并加载镜像（可选：推送到私有仓库）
./scripts/load-images.sh --images-dir ./offline-media/images
# 或推送到私有仓库
./scripts/load-images.sh --images-dir ./offline-media/images \
  --registry registry.example.com:5000 --push

# 3. 安装（如果使用私有仓库，设置 PROM_IMAGE_REGISTRY）
export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
export PROM_STORAGECLASS_NAME="gp3"
export PROM_PVC_SIZE_G="20"
export PLATFORM=ocp
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz
# 如果镜像已推送到私有仓库，设置此变量
export PROM_IMAGE_REGISTRY="registry.example.com:5000"

./scripts/install.sh
```

## 脚本说明

### install.sh

统一安装脚本，支持 K8s/OCP 和在线/离线模式。

**用法：**
```bash
./scripts/install.sh [OPTIONS]
```

**选项：**
- `--platform k8s|ocp`: 指定平台（覆盖环境变量）
- `--offline`: 启用离线模式
- `--chart-dir DIR`: 离线模式下的 chart 目录路径
- `--chart-version VERSION`: 指定 chart 版本（不指定则使用仓库最新版本）
- `--namespace NAMESPACE`: 指定命名空间
- `--dry-run`: 预览模式，不实际执行
- `--help`: 显示帮助信息

### download.sh

下载 Helm chart 和所有 Docker 镜像，生成离线媒体包。

**用法：**
```bash
./scripts/download.sh [OPTIONS]
```

**选项：**
- `--chart-version VERSION`: Chart 版本（不指定则使用仓库最新版本）
- `--output-dir DIR`: 输出目录（默认 `./offline-media`）
- `--pack`: 打包为 tar.gz
- `--help`: 显示帮助信息

**示例：**
```bash
./scripts/download.sh --chart-version 79.8.2 --pack
```

### load-images.sh

从 tar 文件加载 Docker 镜像到本地容器运行时。

**用法：**
```bash
./scripts/load-images.sh [OPTIONS]
```

**选项：**
- `--images-dir DIR`: 镜像目录（默认 `./images`）
- `--registry REGISTRY`: 目标镜像仓库（可选）
- `--push`: 推送镜像到仓库
- `--help`: 显示帮助信息

**示例：**
```bash
# 仅加载镜像
./scripts/load-images.sh --images-dir ./offline-media/images

# 加载并推送到私有仓库
./scripts/load-images.sh --images-dir ./offline-media/images \
  --registry registry.example.com:5000 --push
```

### upgrade.sh

升级已安装的 Prometheus。

**用法：**
```bash
./scripts/upgrade.sh [OPTIONS]
```

**选项：**
- `--chart-version VERSION`: 目标版本
- `--offline`: 离线模式
- `--chart-dir DIR`: 离线模式下的 chart 目录
- `--namespace NAMESPACE`: 命名空间
- `--force`: 强制升级（跳过确认）
- `--help`: 显示帮助信息

### uninstall.sh

卸载 Prometheus 及相关资源。

**用法：**
```bash
./scripts/uninstall.sh [OPTIONS]
```

**选项：**
- `--namespace NAMESPACE`: 命名空间
- `--keep-crds`: 保留 CRDs
- `--keep-storageclass`: 保留 StorageClass
- `--delete-pvcs`: 删除所有相关 PVC（危险操作）
- `--force`: 强制卸载（跳过确认）
- `--help`: 显示帮助信息

## 故障排查

### 安装失败

1. 检查日志文件：`/tmp/prometheus_install-*.log`
2. 验证环境变量是否正确设置
3. 检查集群连接：`kubectl cluster-info` 或 `oc cluster-info`
4. 验证 StorageClass 是否存在：`kubectl get storageclass`

### 镜像拉取失败（离线模式）

1. 确保镜像已加载：`docker images` 或 `podman images`
2. 检查镜像标签是否正确
3. 如果使用私有仓库，确保设置了 `PROM_IMAGE_REGISTRY`

### OCP 特定问题

1. 检查 SCC 授权：`oc get scc privileged -o yaml`
2. 检查 PSA 标签：`oc get namespace prometheus -o yaml`
3. 查看 Pod 事件：`oc describe pod -n prometheus`

## 常见问题

**Q: 不指定版本时用什么版本？如何指定特定 chart 版本？**

A: 不指定 `PROM_CHART_VERSION` 或 `--chart-version` 时，下载与安装均使用**仓库当前最新版本**。若需指定版本，使用环境变量或参数：
```bash
export PROM_CHART_VERSION="79.8.2"
./scripts/install.sh
# 或
./scripts/install.sh --chart-version 79.8.2
```

**Q: 离线安装时如何指定私有镜像仓库？**

A: 设置 `PROM_IMAGE_REGISTRY` 环境变量。该变量适用于 K8s 和 OCP 模式，支持在线和离线安装：

```bash
# 1. 先加载镜像并推送到私有仓库
./scripts/load-images.sh --images-dir ./offline-media/images \
  --registry registry.example.com:5000 --push

# 2. 安装时指定私有仓库地址
export PROM_IMAGE_REGISTRY="registry.example.com:5000"
./scripts/install.sh --offline
```

**工作原理：**
- **K8s 模式**：通过 `--set` 参数覆盖各组件的 `image.registry` 配置
- **OCP 模式**：自动在生成的 `values.yaml` 中为所有组件添加 `image.registry` 配置

**覆盖的组件：**
- prometheusOperator（含 admissionWebhooks.patch 的 certgen 镜像、prometheusConfigReloader）
- prometheus
- alertmanager
- grafana（含 sidecar 镜像，见下）
- prometheus-node-exporter
- kube-state-metrics

**Grafana sidecar 镜像说明**：`quay.io/kiwigrid/k8s-sidecar` 是 Grafana 的 sidecar 容器镜像（k8s-sidecar），用于**仪表盘自动供给**。它会监听带特定 label 的 ConfigMap/Secret，将其中定义的 Grafana 仪表盘同步到 Grafana 的 provisioning 目录，使 kube-prometheus-stack 自带的 Prometheus/Alertmanager 等仪表盘能自动加载，无需手动导入。使用私有仓库时需一并覆盖该镜像的 registry。

**Q: values.yaml 里某些镜像（如 prometheus-config-reloader）的 tag 为空，从哪里找？**

A: 当 values 中 `tag: ""` 时，Helm chart 会使用 **Chart.yaml 的 `appVersion`** 作为镜像 tag。prometheus-config-reloader 的 tag 来自 **prometheus-operator 子 chart** 的 `Chart.yaml`（主 chart 的 `charts/prometheus-operator-*.tgz` 解压后可见）。`download.sh` 已做兜底：会从子 chart 的 Chart.yaml 读取 appVersion 并补充该镜像，避免漏下载。若仍缺镜像，可手动查看 `charts/kube-prometheus-stack/charts/prometheus-operator-*/Chart.yaml` 中的 `appVersion`，对应镜像为 `quay.io/prometheus-operator/prometheus-config-reloader:<appVersion>`。

**Q: 如何保留数据卸载？**

A: 使用 `uninstall.sh` 时不要使用 `--delete-pvcs` 选项，PVC 会保留。

**Q: 如何查看安装日志？**

A: 日志文件默认保存在 `/tmp/prometheus_install-*.log`，文件名包含时间戳。

## 许可证

本项目采用 [MIT 许可证](../LICENSE)。

## 文档

- [快速开始（英文）](QUICKSTART.md) / [快速开始（中文）](QUICKSTART-CN.md)
- [FAQ](FAQ.md) – 常见问题与故障排查
- [Changelog](../CHANGELOG.md) – 版本变更
- [贡献指南](CONTRIBUTING.md) – Issue/PR 与代码规范

## 贡献

欢迎提交 Issue 和 Pull Request。详见 [贡献指南](CONTRIBUTING.md)。
