#!/usr/bin/env bash

###############################################################################
# Prometheus Helm Installation Script
#
# This script installs Prometheus using Helm charts.
# It supports both Kubernetes and OpenShift, online and offline installation.
#
# Usage:
# ./install.sh [OPTIONS]
#
# Options:
# --help              Show this help message
# --version           Show script version
# --platform PLATFORM Specify platform (k8s|ocp)
# --offline           Enable offline installation mode
# --chart-dir DIR     Path to local chart directory (for offline)
# --chart-version VER Specify chart version
# --namespace NS      Kubernetes namespace (default: prometheus)
# --dry-run          Preview installation without executing
# --log-level LEVEL  Set log level (INFO, DEBUG, WARN, ERROR)
#
# Environment Variables:
# See help message for complete list of supported environment variables.
#
###############################################################################

set -euo pipefail

# Script metadata
readonly SCRIPT_NAME="install.sh"
readonly SCRIPT_VERSION="1.0.0"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Default values
readonly DEFAULT_CHART="prometheus-community/kube-prometheus-stack"
readonly DEFAULT_RELEASE="prometheus"
readonly DEFAULT_TIMEOUT="600s"
readonly DEFAULT_NAMESPACE="prometheus"
readonly DEFAULT_LOG_LEVEL="INFO"

# Global variables
CHART="${DEFAULT_CHART}"
RELEASE="${DEFAULT_RELEASE}"
TIME_OUT_SECOND="${DEFAULT_TIMEOUT}"
OFFLINE_INSTALL="${OFFLINE_INSTALL:-false}"
DRY_RUN="${DRY_RUN:-false}"
PROM_KUBE_NAMESPACE="${PROM_KUBE_NAMESPACE:-${DEFAULT_NAMESPACE}}"
PROM_CHART_DIR="${PROM_CHART_DIR:-}"
PROM_CHART_VERSION="${PROM_CHART_VERSION:-}"
PROM_IMAGE_REGISTRY="${PROM_IMAGE_REGISTRY:-}"
PLATFORM="${PLATFORM:-}"
LOG_LEVEL="${LOG_LEVEL:-${DEFAULT_LOG_LEVEL}}"
KUBECTL_CMD=""
VALUES_FILE=""

# Log file path
if [[ -w /tmp ]]; then
  INSTALL_LOG_PATH="/tmp/prometheus_install-$(date +'%Y-%m-%d_%H-%M-%S').log"
else
  INSTALL_LOG_PATH="./prometheus_install-$(date +'%Y-%m-%d_%H-%M-%S').log"
fi

# Track resources created for rollback
ROLLBACK_RESOURCES=()

###############################################################################
# Utility Functions
###############################################################################

log() {
  local level="$1"
  shift
  local message="$*"
  local timestamp
  timestamp=$(date +'%Y-%m-%dT%H:%M:%S%z')
  
  # Check if message should be logged based on log level
  case "${LOG_LEVEL}" in
    ERROR)
      [[ "${level}" != "ERROR" ]] && return 0
      ;;
    WARN)
      [[ "${level}" == "DEBUG" || "${level}" == "INFO" ]] && return 0
      ;;
    INFO)
      [[ "${level}" == "DEBUG" ]] && return 0
      ;;
    DEBUG)
      ;;
  esac
  
  echo "[${level}][${timestamp}]: ${message}" | tee -a "${INSTALL_LOG_PATH}"
}

info() {
  log "INFO" "$@"
}

warn() {
  log "WARN" "$@"
}

error() {
  log "ERROR" "$@"
  exit 1
}

debug() {
  log "DEBUG" "$@"
}

# Check if command is installed
installed() {
  command -v "$1" >/dev/null 2>&1
}

# Show help message
show_help() {
  cat <<EOF
${SCRIPT_NAME} - Prometheus Helm Installation Script v${SCRIPT_VERSION}

Usage:
  ./${SCRIPT_NAME} [OPTIONS]

Options:
  --help              Show this help message
  --version           Show script version
  --platform PLATFORM Specify platform (k8s|ocp, default: auto-detect)
  --offline           Enable offline installation mode
  --chart-dir DIR     Path to local chart directory or .tgz file (for offline)
  --chart-version VER Specify chart version (omit to use latest from repository)
  --namespace NS      Kubernetes namespace (default: ${DEFAULT_NAMESPACE})
  --dry-run          Preview installation without executing
  --log-level LEVEL  Set log level: DEBUG, INFO, WARN, ERROR (default: ${DEFAULT_LOG_LEVEL})

Environment Variables:
  Required:
    PROM_NODE_NAMES              Comma-separated list of node names
    PROM_STORAGECLASS_NAME       StorageClass name
    PROM_PVC_SIZE_G              PVC size in GB

  Optional:
    PLATFORM                     Platform: k8s or ocp (auto-detect if not set)
    INSTALL_MODE                 Installation mode: online or offline (default: online)
    PROM_KUBE_NAMESPACE          Kubernetes namespace (default: ${DEFAULT_NAMESPACE})
    PROM_CHART_VERSION           Chart version (omit to use latest from repository)
    PROM_CHART_DIR               Local chart directory for offline mode
    PROM_IMAGE_REGISTRY          Private image registry for offline mode
    PROM_LOAD_IMAGES             Auto-load images in offline mode (true/false)
    LOG_LEVEL                    Log level: DEBUG, INFO, WARN, ERROR

Examples (set PROM_NODE_NAMES, PROM_STORAGECLASS_NAME, PROM_PVC_SIZE_G first):

  # K8s online (default)
  export PROM_NODE_NAMES="node1,node2,node3"
  export PROM_STORAGECLASS_NAME="standard"
  export PROM_PVC_SIZE_G="30"
  ./${SCRIPT_NAME} --platform k8s

  # K8s offline + private registry
  export PROM_NODE_NAMES="node1,node2,node3"
  export PROM_STORAGECLASS_NAME="standard"
  export PROM_PVC_SIZE_G="30"
  export PROM_IMAGE_REGISTRY="registry.example.com:5000"
  ./${SCRIPT_NAME} --platform k8s --offline --chart-dir ./offline-media/charts/kube-prometheus-stack-81.2.2.tgz

  # OCP online
  export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
  export PROM_STORAGECLASS_NAME="gp3"
  export PROM_PVC_SIZE_G="20"
  ./${SCRIPT_NAME} --platform ocp

  # OCP offline + private registry
  export PROM_NODE_NAMES="worker01.example.com,worker02.example.com"
  export PROM_STORAGECLASS_NAME="gp3"
  export PROM_PVC_SIZE_G="20"
  export PROM_IMAGE_REGISTRY="registry.example.com:5000"
  ./${SCRIPT_NAME} --platform ocp --offline --chart-dir ./offline-media/charts/kube-prometheus-stack-81.2.2.tgz

For more information, visit: https://github.com/prometheus-community/helm-charts
EOF
}

show_version() {
  echo "${SCRIPT_NAME} v${SCRIPT_VERSION}"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case $1 in
      --help|-h)
        show_help
        exit 0
        ;;
      --version|-v)
        show_version
        exit 0
        ;;
      --platform)
        PLATFORM="$2"
        shift 2
        ;;
      --offline)
        OFFLINE_INSTALL=true
        shift
        ;;
      --chart-dir)
        PROM_CHART_DIR="$2"
        shift 2
        ;;
      --chart-version)
        PROM_CHART_VERSION="$2"
        shift 2
        ;;
      --namespace)
        PROM_KUBE_NAMESPACE="$2"
        shift 2
        ;;
      --dry-run)
        DRY_RUN=true
        shift
        ;;
      --log-level)
        LOG_LEVEL="$2"
        shift 2
        ;;
      *)
        error "Unknown option: $1. Use --help for usage information."
        ;;
    esac
  done
}

# Detect platform (k8s or ocp)
detect_platform() {
  if [[ -n "${PLATFORM}" ]]; then
    if [[ "${PLATFORM}" != "k8s" && "${PLATFORM}" != "ocp" ]]; then
      error "Invalid platform: ${PLATFORM}. Must be 'k8s' or 'ocp'."
    fi
    info "Using platform from environment/argument: ${PLATFORM}"
    return 0
  fi

  # Auto-detect: check if oc command exists
  if installed oc; then
    if oc cluster-info &>/dev/null; then
      PLATFORM="ocp"
      info "Auto-detected platform: OpenShift (OCP)"
      return 0
    fi
  fi

  # Default to k8s
  if installed kubectl; then
    if kubectl cluster-info &>/dev/null; then
      PLATFORM="k8s"
      info "Auto-detected platform: Kubernetes (K8s)"
      return 0
    fi
  fi

  error "Cannot detect platform. Please set PLATFORM environment variable (k8s or ocp)."
}

# Get kubectl command (kubectl or oc)
get_kubectl_cmd() {
  if [[ "${PLATFORM}" == "ocp" ]]; then
    echo "oc"
  else
    echo "kubectl"
  fi
}

# Check prerequisites
check_prerequisites() {
  local missing_tools=()
  
  # Detect platform first
  detect_platform
  KUBECTL_CMD=$(get_kubectl_cmd)
  
  if ! installed "${KUBECTL_CMD}"; then
    if [[ "${PLATFORM}" == "ocp" ]]; then
      warn "oc is not installed. Installation instructions:"
      warn "  Visit: https://docs.openshift.com/container-platform/latest/cli_reference/openshift_cli/getting-started-cli.html"
    else
      missing_tools+=("kubectl")
    fi
  fi
  
  if ! installed helm; then
    missing_tools+=("helm")
  fi
  
  if ! installed curl; then
    missing_tools+=("curl")
  fi
  
  if [[ ${#missing_tools[@]} -gt 0 ]]; then
    for tool in "${missing_tools[@]}"; do
      case "${tool}" in
        kubectl)
          install_kubectl
          ;;
        helm)
          install_helm
          ;;
        curl)
          error "curl is required. Please install it first."
          ;;
      esac
    done
  fi
  
  # Verify cluster connection
  if ! ${KUBECTL_CMD} cluster-info &>/dev/null; then
    error "Cannot connect to ${PLATFORM^^} cluster. Please check your kubeconfig."
  fi
}

# Install kubectl
install_kubectl() {
  info "Installing kubectl..."
  local arch
  arch=$(uname -m)
  case "${arch}" in
    x86_64) arch="amd64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) arch="${arch}" ;;
  esac
  
  local os
  os=$(uname -s | tr '[:upper:]' '[:lower:]')
  
  if ! curl -LOs "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/${os}/${arch}/kubectl"; then
    error "Failed to download kubectl. Please check network connectivity."
  fi
  
  chmod +x kubectl
  if ! sudo mv kubectl /usr/local/bin/kubectl 2>/dev/null; then
    if ! mv kubectl ~/.local/bin/kubectl 2>/dev/null; then
      error "Failed to install kubectl. Please install manually."
    fi
  fi
  
  info "kubectl installed successfully"
}

# Install helm
install_helm() {
  info "Installing helm..."
  if ! curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3; then
    error "Failed to download helm install script. Please check network connectivity."
  fi
  chmod 700 get_helm.sh
  if ! ./get_helm.sh; then
    error "Failed to install helm."
  fi
  rm -f get_helm.sh
  info "Helm installed successfully"
}

# Initialize log file
init_log() {
  touch "${INSTALL_LOG_PATH}" || error "Cannot create log file: ${INSTALL_LOG_PATH}"
  info "Log file: ${INSTALL_LOG_PATH}"
  debug "Script version: ${SCRIPT_VERSION}"
  debug "Platform: ${PLATFORM}"
  debug "Install mode: ${OFFLINE_INSTALL:-online}"
}

# Validate required environment variables
validate_environment() {
  local missing_vars=()
  
  [[ -z "${PROM_STORAGECLASS_NAME:-}" ]] && missing_vars+=("PROM_STORAGECLASS_NAME")
  [[ -z "${PROM_PVC_SIZE_G:-}" ]] && missing_vars+=("PROM_PVC_SIZE_G")
  [[ -z "${PROM_NODE_NAMES:-}" ]] && missing_vars+=("PROM_NODE_NAMES")
  
  if [[ ${#missing_vars[@]} -gt 0 ]]; then
    error "Missing required environment variables: ${missing_vars[*]}

Please set the required environment variables before running the script.
See --help for more information."
  fi
  
  # Verify StorageClass exists
  if ! ${KUBECTL_CMD} get storageclass "${PROM_STORAGECLASS_NAME}" &>/dev/null; then
    error "StorageClass '${PROM_STORAGECLASS_NAME}' not found. Please check the name."
  fi
  
  # For offline mode, check chart directory
  if [[ "${OFFLINE_INSTALL}" == "true" ]]; then
    if [[ -z "${PROM_CHART_DIR}" ]]; then
      detect_offline_media
    fi
    
    if [[ -z "${PROM_CHART_DIR}" ]]; then
      error "PROM_CHART_DIR must be set for offline installation.
Or place charts in ./offline-media/charts/ directory."
    fi
  fi
}

# Detect offline media directory
detect_offline_media() {
  local possible_dirs=(
    "./offline-media/charts"
    "../offline-media/charts"
    "${SCRIPT_DIR}/../offline-media/charts"
    "${ROOT_DIR}/offline-media/charts"
  )
  
  for dir in "${possible_dirs[@]}"; do
    if [[ -d "${dir}" ]]; then
      # Look for chart tgz file
      local chart_file
      chart_file=$(find "${dir}" -maxdepth 1 -name "kube-prometheus-stack-*.tgz" -type f | head -1)
      if [[ -n "${chart_file}" ]]; then
        PROM_CHART_DIR="${chart_file}"
        info "Auto-detected chart: ${PROM_CHART_DIR}"
        return 0
      fi
      
      # Look for extracted chart directory
      local chart_dir
      chart_dir=$(find "${dir}" -maxdepth 1 -type d -name "kube-prometheus-stack*" | head -1)
      if [[ -n "${chart_dir}" ]] && [[ -f "${chart_dir}/Chart.yaml" ]]; then
        PROM_CHART_DIR="${chart_dir}"
        info "Auto-detected chart directory: ${PROM_CHART_DIR}"
        return 0
      fi
    fi
  done
}

# Label nodes
label_nodes() {
  local node_names="${PROM_NODE_NAMES}"
  IFS="," read -r -a node_array <<< "${node_names}"
  
  for node in "${node_array[@]}"; do
    node=$(echo "${node}" | xargs) # trim whitespace
    [[ -z "${node}" ]] && continue
    
    info "Labeling node: ${node} with prometheus.node=enable"
    if [[ "${DRY_RUN}" == "true" ]]; then
      debug "Would run: ${KUBECTL_CMD} label node ${node} 'prometheus.node=enable' --overwrite"
    else
      if ${KUBECTL_CMD} label node "${node}" 'prometheus.node=enable' --overwrite &>/dev/null; then
        info "Successfully labeled node: ${node}"
      else
        error "Failed to label node: ${node}. Please check node name and permissions."
      fi
    fi
  done
}

# Create namespace
create_namespace() {
  info "Creating namespace: ${PROM_KUBE_NAMESPACE}"
  if [[ "${DRY_RUN}" == "true" ]]; then
    debug "Would create namespace: ${PROM_KUBE_NAMESPACE}"
    return 0
  fi
  
  ${KUBECTL_CMD} create namespace "${PROM_KUBE_NAMESPACE}" --dry-run=client -o yaml | ${KUBECTL_CMD} apply -f - || {
    error "Failed to create namespace: ${PROM_KUBE_NAMESPACE}"
  }
}

# Setup K8s namespace
setup_k8s_namespace() {
  info "Configuring K8s namespace..."
  
  # Disable Consul injection if needed
  if ${KUBECTL_CMD} get namespace "${PROM_KUBE_NAMESPACE}" -o jsonpath='{.metadata.labels}' 2>/dev/null | grep -q consul; then
    info "Disabling Consul injection for ${PROM_KUBE_NAMESPACE}..."
    ${KUBECTL_CMD} label namespace "${PROM_KUBE_NAMESPACE}" \
      consul.hashicorp.com/connect-inject=disabled --overwrite &>/dev/null || true
  fi
}

# Setup OCP namespace
setup_ocp_namespace() {
  info "Configuring OCP namespace..."
  
  # Set PSA labels
  info "Setting PSA labels..."
  ${KUBECTL_CMD} label namespace "${PROM_KUBE_NAMESPACE}" \
    pod-security.kubernetes.io/enforce=privileged \
    pod-security.kubernetes.io/warn=privileged \
    --overwrite &>/dev/null || true
  
  # Grant SCC
  info "Granting privileged SCC to namespace ServiceAccounts..."
  oc adm policy add-scc-to-group privileged "system:serviceaccounts:${PROM_KUBE_NAMESPACE}" &>/dev/null || {
    warn "Failed to grant SCC. You may need to do it manually."
  }
}

# Initialize Helm repository (online mode)
init_helm_repo() {
  if [[ "${OFFLINE_INSTALL}" == "true" ]]; then
    return 0
  fi
  
  info "Adding Helm repository: prometheus-community"
  if [[ "${DRY_RUN}" == "true" ]]; then
    debug "Would run: helm repo add prometheus-community https://prometheus-community.github.io/helm-charts"
    debug "Would run: helm repo update prometheus-community"
    return 0
  fi
  
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts &>/dev/null || \
    error "Failed to add Helm repository. Check network connectivity."
  
  info "Updating Helm repository..."
  helm repo update prometheus-community 2>/dev/null || \
    error "Failed to update Helm repository."
}

# Generate K8s values (using --set flags)
get_k8s_helm_args() {
  local args=(
    "--namespace" "${PROM_KUBE_NAMESPACE}"
    "--create-namespace"
    "--set" "prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues=false"
    "--set" "prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues=false"
    "--set" "prometheusOperator.prometheusConfigReloader.admissionWebhooks.patch.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key=prometheus.node"
    "--set" "prometheusOperator.prometheusConfigReloader.admissionWebhooks.patch.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator=Exists"
    "--set" "prometheusOperator.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key=prometheus.node"
    "--set" "prometheusOperator.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator=Exists"
    "--set" "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.storageClassName=${PROM_STORAGECLASS_NAME}"
    "--set" "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.accessModes[0]=ReadWriteOnce"
    "--set" "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.resources.requests.storage=${PROM_PVC_SIZE_G}Gi"
    "--set" "prometheus.prometheusSpec.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key=prometheus.node"
    "--set" "prometheus.prometheusSpec.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator=Exists"
    "--set" "alertmanager.alertmanagerSpec.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key=prometheus.node"
    "--set" "alertmanager.alertmanagerSpec.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator=Exists"
    "--set" "grafana.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key=prometheus.node"
    "--set" "grafana.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator=Exists"
    "--set" "kube-state-metrics.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key=prometheus.node"
    "--set" "kube-state-metrics.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator=Exists"
    "--timeout" "${TIME_OUT_SECOND}"
    "--wait"
  )
  
  if [[ -n "${PROM_CHART_VERSION}" ]]; then
    args+=("--version" "${PROM_CHART_VERSION}")
  fi
  
  echo "${args[@]}"
}

# Generate OCP values file
generate_ocp_values() {
  VALUES_FILE="/tmp/prometheus-ocp-values-$(date +'%Y%m%d-%H%M%S').yaml"
  
  cat > "${VALUES_FILE}" <<EOF
commonLabels:
  openshift.io/cluster-monitoring: "true"

prometheusOperator:
  admissionWebhooks:
    patch:
      securityContext: { runAsUser: null, runAsGroup: null, fsGroup: null, runAsNonRoot: false }
      containerSecurityContext: { runAsUser: null, runAsGroup: null, runAsNonRoot: false }
      podAnnotations: {}
  securityContext: {}
  containerSecurityContext: {}
  nodeSelector:
    prometheus.node: "enable"

prometheus-node-exporter:
  enabled: true
  service:
    port: 9115
    targetPort: 9115
  extraArgs: []
  containerSecurityContext:
    runAsUser: 0
    runAsNonRoot: false
    privileged: true
  securityContext:
    runAsUser: 0
    runAsGroup: 0
    fsGroup: 0
    runAsNonRoot: false
  hostNetwork: true
  hostPID: true
  nodeSelector:
    prometheus.node: "enable"

grafana:
  enabled: true
  adminPassword: "password2026"
  service:
    type: NodePort
    nodePort: null
  securityContext: {}
  containerSecurityContext: {}
  initChownData:
    enabled: false
  persistence:
    enabled: true
    storageClassName: "${PROM_STORAGECLASS_NAME}"
    size: "${PROM_PVC_SIZE_G}Gi"
  nodeSelector:
    prometheus.node: "enable"

prometheus:
  service:
    type: NodePort
    nodePort: null
  prometheusSpec:
    retention: 15d
    replicas: 1
    securityContext: { runAsUser: null, runAsNonRoot: false, fsGroup: null }
    nodeSelector:
      prometheus.node: "enable"
    storageSpec:
      volumeClaimTemplate:
        spec:
          storageClassName: "${PROM_STORAGECLASS_NAME}"
          accessModes: ["ReadWriteOnce"]
          resources:
            requests:
              storage: "${PROM_PVC_SIZE_G}Gi"
    serviceMonitorSelectorNilUsesHelmValues: false
    podMonitorSelectorNilUsesHelmValues: false

alertmanager:
  alertmanagerSpec:
    replicas: 1
    securityContext: { runAsUser: null, runAsNonRoot: false }
    nodeSelector:
      prometheus.node: "enable"
    storage:
      volumeClaimTemplate:
        spec:
          storageClassName: "${PROM_STORAGECLASS_NAME}"
          resources:
            requests:
              storage: 10Gi

kube-state-metrics:
  enabled: true
  nodeSelector:
    prometheus.node: "enable"
  securityContext: {}
  containerSecurityContext: {}
EOF

  # Add image registry configuration if specified
  if [[ -n "${PROM_IMAGE_REGISTRY}" ]]; then
    local registry="${PROM_IMAGE_REGISTRY%/}"
    info "Adding private image registry to OCP values: ${registry}"
    
    # Use sed to insert registry configuration after component names
    # prometheusOperator: (operator image + prometheusConfigReloader used by Alertmanager/Prometheus init containers)
    sed -i "/^prometheusOperator:$/a\\
  image:\\
    registry: ${registry}\\
  prometheusConfigReloader:\\
    image:\\
      registry: ${registry}" "${VALUES_FILE}"
    
    # prometheusOperator.admissionWebhooks.patch (certgen job image)
    sed -i "/^    patch:$/a\\
      image:\\
        registry: ${registry}" "${VALUES_FILE}"
    
    # prometheus-node-exporter:
    sed -i "/^prometheus-node-exporter:$/a\\
  image:\\
    registry: ${registry}" "${VALUES_FILE}"
    
    # grafana (main image + sidecar image for dashboard provisioning)
    sed -i "/^grafana:$/a\\
  image:\\
    registry: ${registry}\\
  sidecar:\\
    image:\\
      registry: ${registry}" "${VALUES_FILE}"
    
    # prometheus.prometheusSpec:
    sed -i "/^  prometheusSpec:$/a\\
    image:\\
      registry: ${registry}" "${VALUES_FILE}"
    
    # alertmanager.alertmanagerSpec:
    sed -i "/^  alertmanagerSpec:$/a\\
    image:\\
      registry: ${registry}" "${VALUES_FILE}"
    
    # kube-state-metrics:
    sed -i "/^kube-state-metrics:$/a\\
  image:\\
    registry: ${registry}" "${VALUES_FILE}"
  fi

  info "Generated OCP values file: ${VALUES_FILE}"
}

# Prepare chart directory for offline installation
prepare_offline_chart() {
  local chart_path="${PROM_CHART_DIR}"
  
  # Resolve relative path
  if [[ ! "${chart_path}" =~ ^/ ]]; then
    chart_path="$(cd "$(dirname "${chart_path}")" 2>/dev/null && pwd)/$(basename "${chart_path}")" || \
      chart_path="$(realpath "${PROM_CHART_DIR}" 2>/dev/null || echo "${PROM_CHART_DIR}")"
  fi
  
  # If it's a tgz file, extract it
  if [[ -f "${chart_path}" ]] && [[ "${chart_path}" == *.tgz ]]; then
    local chart_dir
    chart_dir=$(dirname "${chart_path}")
    local chart_name
    chart_name=$(basename "${chart_path}" .tgz)
    local chart_extracted="${chart_dir}/${chart_name}"
    
    if [[ ! -d "${chart_extracted}" ]] || [[ ! -f "${chart_extracted}/Chart.yaml" ]]; then
      info "Extracting chart: ${chart_path}"
      tar -xzf "${chart_path}" -C "${chart_dir}" || \
        error "Failed to extract chart"
    fi
    
    # Find the actual chart root directory
    # Note: helm pull downloads extract to chart name directory (e.g., kube-prometheus-stack/)
    # not the filename directory (e.g., kube-prometheus-stack-81.2.2/)
    local chart_root=""
    local chart_name_base="kube-prometheus-stack"
    
    # Strategy 1: Direct chart name directory (most common case)
    # kube-prometheus-stack-81.2.2.tgz -> kube-prometheus-stack/Chart.yaml
    if [[ -f "${chart_dir}/${chart_name_base}/Chart.yaml" ]] && [[ -d "${chart_dir}/${chart_name_base}/templates" ]]; then
      chart_root="${chart_dir}/${chart_name_base}"
    # Strategy 2: Versioned directory directly contains Chart.yaml
    # kube-prometheus-stack-81.2.2.tgz -> kube-prometheus-stack-81.2.2/Chart.yaml
    elif [[ -f "${chart_extracted}/Chart.yaml" ]] && [[ -d "${chart_extracted}/templates" ]]; then
      chart_root="${chart_extracted}"
    # Strategy 3: Nested structure (versioned dir + chart name dir)
    # kube-prometheus-stack-81.2.2.tgz -> kube-prometheus-stack-81.2.2/kube-prometheus-stack/Chart.yaml
    elif [[ -d "${chart_extracted}/${chart_name_base}" ]] && [[ -f "${chart_extracted}/${chart_name_base}/Chart.yaml" ]]; then
      chart_root="${chart_extracted}/${chart_name_base}"
    # Strategy 4: Fallback - find any directory with Chart.yaml and templates/
    else
      while IFS= read -r f; do
        local d
        d=$(dirname "${f}")
        if [[ -d "${d}/templates" ]]; then
          chart_root="${d}"
          break
        fi
      done < <(find "${chart_dir}" -name "Chart.yaml" -type f 2>/dev/null | grep -v "/charts/")
      
      # If still not found, try to get any Chart.yaml directory
      if [[ -z "${chart_root}" ]]; then
        local found_chart
        found_chart=$(find "${chart_dir}" -name "Chart.yaml" -type f 2>/dev/null | grep -v "/charts/" | head -1 | xargs dirname 2>/dev/null || echo "")
        if [[ -n "${found_chart}" ]]; then
          chart_root="${found_chart}"
        fi
      fi
    fi
    
    if [[ -z "${chart_root}" ]] || [[ ! -f "${chart_root}/Chart.yaml" ]]; then
      error "Failed to find Chart.yaml in extracted chart"
      error "Extracted directory structure:"
      find "${chart_dir}" -maxdepth 3 -type d 2>/dev/null | head -20 | while IFS= read -r d; do
        error "  ${d}"
      done
      return 1
    fi
    
    PROM_CHART_DIR="${chart_root}"
  fi
  
  # Final validation
  if [[ ! -f "${PROM_CHART_DIR}/Chart.yaml" ]]; then
    error "Invalid chart directory (missing Chart.yaml): ${PROM_CHART_DIR}"
    return 1
  fi
  
  info "Using chart directory: ${PROM_CHART_DIR}"
}

# Load offline images
load_offline_images() {
  if [[ "${OFFLINE_INSTALL}" != "true" ]]; then
    return 0
  fi
  
  if [[ "${PROM_LOAD_IMAGES:-}" != "true" ]]; then
    return 0
  fi
  
  local images_dir=""
  local possible_dirs=(
    "./offline-media/images"
    "../offline-media/images"
    "${SCRIPT_DIR}/../offline-media/images"
    "${ROOT_DIR}/offline-media/images"
  )
  
  for dir in "${possible_dirs[@]}"; do
    if [[ -d "${dir}" ]] && [[ -n "$(find "${dir}" -name "*.tar" -type f)" ]]; then
      images_dir="${dir}"
      break
    fi
  done
  
  if [[ -z "${images_dir}" ]]; then
    warn "PROM_LOAD_IMAGES is set but no images directory found"
    return 0
  fi
  
  info "Loading images from: ${images_dir}"
  
  local load_script="${SCRIPT_DIR}/load-images.sh"
  if [[ -f "${load_script}" ]]; then
    if [[ "${DRY_RUN}" == "true" ]]; then
      debug "Would run: ${load_script} --images-dir ${images_dir}"
    else
      bash "${load_script}" --images-dir "${images_dir}" 2>&1 | tee -a "${INSTALL_LOG_PATH}" || {
        warn "Failed to load images. You may need to load them manually."
      }
    fi
  else
    warn "load-images.sh not found, skipping image loading"
  fi
}

# Online installation
online_install_prometheus() {
  info "Starting online installation..."
  
  # Check if already installed
  if helm status "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" &>/dev/null; then
    error "${RELEASE} is already installed in namespace ${PROM_KUBE_NAMESPACE}.
Please uninstall it first using: helm uninstall ${RELEASE} -n ${PROM_KUBE_NAMESPACE}"
  fi
  
  # Build helm install command
  local helm_args
  if [[ "${PLATFORM}" == "ocp" ]]; then
    generate_ocp_values
    helm_args=(
      "${RELEASE}" "${CHART}"
      "-f" "${VALUES_FILE}"
      "--namespace" "${PROM_KUBE_NAMESPACE}"
      "--timeout" "${TIME_OUT_SECOND}"
      "--wait"
    )
    if [[ -n "${PROM_CHART_VERSION}" ]]; then
      helm_args+=("--version" "${PROM_CHART_VERSION}")
    fi
  else
    # K8s mode - use --set flags
    read -r -a helm_args <<< "$(get_k8s_helm_args)"
    helm_args=("${RELEASE}" "${CHART}" "${helm_args[@]}")
  fi
  
  info "Installing ${RELEASE} (this may take several minutes)..."
  if [[ "${DRY_RUN}" == "true" ]]; then
    debug "Would run: helm install ${helm_args[*]}"
    info "Dry-run mode: Skipping actual installation"
  else
    if helm install "${helm_args[@]}" 2>&1 | tee -a "${INSTALL_LOG_PATH}"; then
      ROLLBACK_RESOURCES+=("helm:${RELEASE}:${PROM_KUBE_NAMESPACE}")
      info "Helm installation completed successfully"
    else
      error "Helm installation failed. Check logs for details."
    fi
  fi
}

# Offline installation
offline_install_prometheus() {
  info "Starting offline installation..."
  
  # Check if already installed
  if helm status "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" &>/dev/null; then
    error "${RELEASE} is already installed in namespace ${PROM_KUBE_NAMESPACE}.
Please uninstall it first using: helm uninstall ${RELEASE} -n ${PROM_KUBE_NAMESPACE}"
  fi
  
  # Prepare chart directory
  prepare_offline_chart
  
  # Setup image registry (no trailing slash - chart concatenates registry/repository:tag)
  local image_registry=""
  if [[ -n "${PROM_IMAGE_REGISTRY}" ]]; then
    image_registry="${PROM_IMAGE_REGISTRY%/}"
    info "Using image registry: ${image_registry}"
  fi
  
  # Build helm install command
  local helm_args
  if [[ "${PLATFORM}" == "ocp" ]]; then
    generate_ocp_values
    helm_args=(
      "${RELEASE}" "${PROM_CHART_DIR}"
      "-f" "${VALUES_FILE}"
      "--namespace" "${PROM_KUBE_NAMESPACE}"
      "--timeout" "${TIME_OUT_SECOND}"
      "--wait"
    )
    
    # Image registry is already handled in generate_ocp_values() if PROM_IMAGE_REGISTRY is set
  else
    # K8s mode
    read -r -a k8s_args <<< "$(get_k8s_helm_args)"
    helm_args=("${RELEASE}" "${PROM_CHART_DIR}" "${k8s_args[@]}")
    
    # Add image registry overrides
    if [[ -n "${image_registry}" ]]; then
      # Add registry overrides for all components (including admission webhook certgen job)
      helm_args+=(
        "--set" "prometheusOperator.image.registry=${image_registry}"
        "--set" "prometheusOperator.admissionWebhooks.patch.image.registry=${image_registry}"
        "--set" "prometheusOperator.prometheusConfigReloader.image.registry=${image_registry}"
        "--set" "prometheus.prometheusSpec.image.registry=${image_registry}"
        "--set" "alertmanager.alertmanagerSpec.image.registry=${image_registry}"
        "--set" "grafana.image.registry=${image_registry}"
        "--set" "grafana.sidecar.image.registry=${image_registry}"
        "--set" "prometheus-node-exporter.image.registry=${image_registry}"
        "--set" "kube-state-metrics.image.registry=${image_registry}"
      )
    fi
  fi
  
  info "Installing ${RELEASE} from local chart: ${PROM_CHART_DIR}"
  if [[ "${DRY_RUN}" == "true" ]]; then
    debug "Would run: helm install ${helm_args[*]}"
    info "Dry-run mode: Skipping actual installation"
  else
    if helm install "${helm_args[@]}" 2>&1 | tee -a "${INSTALL_LOG_PATH}"; then
      ROLLBACK_RESOURCES+=("helm:${RELEASE}:${PROM_KUBE_NAMESPACE}")
      info "Helm installation completed successfully"
    else
      error "Helm installation failed. Check logs for details."
    fi
  fi
}

# Verify installation
verify_installed() {
  info "Verifying installation..."
  
  if [[ "${DRY_RUN}" == "true" ]]; then
    info "Dry-run mode: Skipping verification"
    return 0
  fi
  
  # Check Helm release status
  local status
  status=$(helm status "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" 2>/dev/null | grep ^STATUS: | awk '{print $2}' || echo "")
  if [[ "${status}" != "deployed" ]]; then
    error "Helm release status is '${status}', expected 'deployed'. Check: helm status ${RELEASE} -n ${PROM_KUBE_NAMESPACE}"
  fi
  info "Helm release status: ${status}"
  
  # Check pods
  info "Checking pods..."
  sleep 5  # Give pods time to start
  local pod_count
  pod_count=$(${KUBECTL_CMD} get pods -n "${PROM_KUBE_NAMESPACE}" --no-headers 2>/dev/null | wc -l || echo "0")
  if [[ "${pod_count}" -gt 0 ]]; then
    info "Found ${pod_count} pod(s) in namespace ${PROM_KUBE_NAMESPACE}"
    ${KUBECTL_CMD} get pods -n "${PROM_KUBE_NAMESPACE}" | head -10
  else
    warn "No pods found yet. This may be normal during initial installation."
  fi
  
  info "Installation verification completed"
}

# Rollback on failure
rollback() {
  if [[ ${#ROLLBACK_RESOURCES[@]} -eq 0 ]]; then
    return 0
  fi
  
  warn "Rolling back installed resources..."
  for resource in "${ROLLBACK_RESOURCES[@]}"; do
    local type name namespace
    IFS=':' read -r type name namespace <<< "${resource}"
    case "${type}" in
      helm)
        warn "Uninstalling Helm release: ${name}"
        helm uninstall "${name}" -n "${namespace}" --ignore-not-found &>/dev/null || true
        ;;
    esac
  done
  warn "Rollback completed"
}

# Main function
main() {
  # Parse arguments first
  parse_args "$@"
  
  # Initialize logging
  init_log
  
  # Show version info
  info "Prometheus Helm Installation Script v${SCRIPT_VERSION}"
  
  if [[ "${DRY_RUN}" == "true" ]]; then
    info "DRY-RUN MODE: No changes will be made"
  fi
  
  # Check prerequisites
  check_prerequisites
  
  # Validate environment
  validate_environment
  
  # Label nodes
  label_nodes
  
  # Create and setup namespace
  create_namespace
  if [[ "${PLATFORM}" == "ocp" ]]; then
    setup_ocp_namespace
  else
    setup_k8s_namespace
  fi
  
  # Initialize Helm repo (online mode)
  init_helm_repo
  
  # Load images if in offline mode and requested
  if [[ "${OFFLINE_INSTALL}" == "true" ]]; then
    load_offline_images
  fi
  
  # Install based on mode
  if [[ "${OFFLINE_INSTALL}" == "true" ]]; then
    offline_install_prometheus
  else
    online_install_prometheus
  fi
  
  # Verify installation
  verify_installed
  
  # Cleanup temporary files
  [[ -n "${VALUES_FILE}" ]] && [[ -f "${VALUES_FILE}" ]] && rm -f "${VALUES_FILE}" || true
  
  info "Installation completed successfully!"
  info "Next steps:"
  info " 1. Verify pods are running: ${KUBECTL_CMD} get pods -n ${PROM_KUBE_NAMESPACE}"
  info " 2. Check services: ${KUBECTL_CMD} get svc -n ${PROM_KUBE_NAMESPACE}"
  info " 3. Access Grafana (if enabled): ${KUBECTL_CMD} port-forward -n ${PROM_KUBE_NAMESPACE} svc/prometheus-grafana 3000:80"
}

# Trap errors and rollback
trap 'if [[ $? -ne 0 ]]; then rollback; fi' EXIT

# Run main function
main "$@"
