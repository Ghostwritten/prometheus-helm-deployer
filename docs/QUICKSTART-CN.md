# 快速开始指南

## 前置要求

- Kubernetes 或 OpenShift 集群访问权限
- kubectl 或 oc 命令（脚本可自动安装）
- Helm 3.x（脚本可自动安装）
- 对于离线安装：需要先运行 `download.sh` 下载离线媒体

## 环境变量设置

### 必需变量

```bash
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
```

### 可选变量

不指定 `PROM_CHART_VERSION` 或 `--chart-version` 时，下载与安装均使用**仓库当前最新版本**。

```bash
export PLATFORM="k8s"              # 或 "ocp"，默认自动检测
export INSTALL_MODE="online"      # 或 "offline"
export PROM_KUBE_NAMESPACE="prometheus"  # 默认: prometheus
export PROM_CHART_VERSION=""             # 不指定则使用仓库最新版本
export LOG_LEVEL="INFO"            # DEBUG, INFO, WARN, ERROR
```

## 安装场景示例

### 场景 1: K8s 在线安装

```bash
# 1. 设置环境变量
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
export PLATFORM=k8s

# 2. 运行安装脚本
./scripts/install.sh
```

### 场景 2: K8s 离线安装

```bash
# 步骤 1: 在有网络的机器上下载离线媒体
./scripts/download.sh --chart-version 79.8.2 --pack

# 步骤 2: 将 offline-media 目录传输到目标机器

# 步骤 3: 在目标机器上加载镜像
./scripts/load-images.sh --images-dir ./offline-media/images

# 步骤 4: 设置环境变量并安装
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
export PLATFORM=k8s
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz

./scripts/install.sh --offline
```

### 场景 2a: K8s 离线安装（使用私有镜像仓库）

```bash
# 步骤 1-2: 同上

# 步骤 3: 加载镜像并推送到私有仓库
./scripts/load-images.sh --images-dir ./offline-media/images \
  --registry registry.example.com:5000 --push

# 步骤 4: 设置环境变量（包括私有仓库地址）并安装
export PROM_NODE_NAMES="node1,node2,node3"
export PROM_STORAGECLASS_NAME="standard"
export PROM_PVC_SIZE_G="30"
export PLATFORM=k8s
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz
export PROM_IMAGE_REGISTRY="registry.example.com:5000"  # 指定私有仓库

./scripts/install.sh --offline
```

### 场景 3: OCP 在线安装

```bash
export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
export PROM_STORAGECLASS_NAME="gp3"
export PROM_PVC_SIZE_G="20"
export PLATFORM=ocp

./scripts/install.sh
```

### 场景 4: OCP 离线安装

```bash
# 步骤 1: 下载离线媒体（在有网络的机器上）
./scripts/download.sh --chart-version 79.8.2

# 步骤 2: 传输并加载镜像
./scripts/load-images.sh --images-dir ./offline-media/images

# 步骤 3: 安装
export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
export PROM_STORAGECLASS_NAME="gp3"
export PROM_PVC_SIZE_G="20"
export PLATFORM=ocp
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz

./scripts/install.sh --offline
```

### 场景 4a: OCP 离线安装（使用私有镜像仓库）

```bash
# 步骤 1: 下载离线媒体（在有网络的机器上）
./scripts/download.sh --chart-version 79.8.2

# 步骤 2: 传输并加载镜像到私有仓库
./scripts/load-images.sh --images-dir ./offline-media/images \
  --registry registry.example.com:5000 --push

# 步骤 3: 安装（指定私有仓库地址）
export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
export PROM_STORAGECLASS_NAME="gp3"
export PROM_PVC_SIZE_G="20"
export PLATFORM=ocp
export INSTALL_MODE=offline
export PROM_CHART_DIR=./offline-media/charts/kube-prometheus-stack-79.8.2.tgz
export PROM_IMAGE_REGISTRY="registry.example.com:5000"  # 指定私有仓库

./scripts/install.sh --offline
```

## 升级示例

### 在线升级

```bash
# 升级到最新版本
./scripts/upgrade.sh

# 升级到指定版本
./scripts/upgrade.sh --chart-version 80.0.0
```

### 离线升级

```bash
# 先下载新版本的离线媒体
./scripts/download.sh --chart-version 80.0.0

# 加载新镜像
./scripts/load-images.sh --images-dir ./offline-media/images

# 执行升级
./scripts/upgrade.sh --offline \
  --chart-dir ./offline-media/charts/kube-prometheus-stack-80.0.0.tgz
```

## 卸载示例

### 标准卸载

```bash
./scripts/uninstall.sh
```

### 完全卸载（包括 PVC）

```bash
# 警告：这会删除所有数据！
./scripts/uninstall.sh --delete-pvcs --force
```

### 保留 CRDs 的卸载

```bash
./scripts/uninstall.sh --keep-crds
```

## 验证安装

安装完成后，验证 Prometheus 是否正常运行：

```bash
# 检查 Helm release 状态
helm status prometheus -n prometheus

# 检查 Pod 状态
kubectl get pods -n prometheus

# 检查服务
kubectl get svc -n prometheus

# 访问 Grafana（如果启用）
kubectl port-forward -n prometheus svc/prometheus-grafana 3000:80
# 然后访问 http://localhost:3000
# 默认用户名: admin
# 默认密码: 见 Helm values 或 OCP 文档
```

## 故障排查

离线安装时若镜像未加载或未推送到私有仓库，需设置 `PROM_IMAGE_REGISTRY` 并确保集群能访问该仓库。

### 安装失败

1. 检查日志文件：`/tmp/prometheus_install-*.log`
2. 验证环境变量：`env | grep PROM_`
3. 检查集群连接：`kubectl cluster-info`
4. 验证 StorageClass：`kubectl get storageclass`

### Pod 无法启动

1. 检查 Pod 状态：`kubectl describe pod -n prometheus <pod-name>`
2. 查看 Pod 日志：`kubectl logs -n prometheus <pod-name>`
3. 检查节点标签：`kubectl get nodes -l prometheus.node=enable`

### OCP 特定问题

1. 检查 SCC 授权：`oc get scc privileged -o yaml`
2. 检查 PSA 标签：`oc get namespace prometheus -o yaml`
3. 查看事件：`oc get events -n prometheus --sort-by='.lastTimestamp'`

## 常用命令

```bash
# 查看所有脚本帮助
./scripts/install.sh --help
./scripts/upgrade.sh --help
./scripts/uninstall.sh --help
./scripts/download.sh --help
./scripts/load-images.sh --help

# 预览安装（不实际执行）
./scripts/install.sh --dry-run

# 查看详细日志
export LOG_LEVEL=DEBUG
./scripts/install.sh
```

## 下一步

- 配置 Prometheus 告警规则
- 设置 ServiceMonitor 和 PodMonitor
- 配置 Grafana 数据源和仪表板
- 设置持久化存储和备份策略

更多详细信息请参考 [README](../README.md)（英文）或 [README-CN.md](README-CN.md)（中文）。
