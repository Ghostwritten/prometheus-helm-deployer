#!/usr/bin/env bash

###############################################################################
# Prometheus Upgrade Script
#
# This script upgrades Prometheus to a new version.
#
# Usage:
# ./upgrade.sh [OPTIONS]
#
# Options:
# --help              Show this help message
# --platform PLATFORM Specify platform (k8s|ocp, default: auto-detect)
# --namespace NS      Kubernetes namespace (default: prometheus)
# --release RELEASE   Helm release name (default: prometheus)
# --chart-version VER Specify target chart version
# --offline           Use offline mode with local chart
# --chart-dir DIR     Path to local chart directory or .tgz file (for offline)
# --dry-run           Preview upgrade without executing
# --force             Force upgrade without confirmation
# --log-level LEVEL   Set log level (INFO, DEBUG, WARN, ERROR)
#
# Environment: PROM_IMAGE_REGISTRY for private registry (K8s/OCP).
#
###############################################################################

set -euo pipefail

# Script metadata
readonly SCRIPT_NAME="upgrade.sh"
readonly SCRIPT_VERSION="1.0.0"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Default values
readonly DEFAULT_NAMESPACE="prometheus"
readonly DEFAULT_RELEASE="prometheus"
readonly DEFAULT_CHART="prometheus-community/kube-prometheus-stack"
readonly DEFAULT_TIMEOUT="600s"
readonly DEFAULT_LOG_LEVEL="INFO"

# Global variables
PROM_KUBE_NAMESPACE="${PROM_KUBE_NAMESPACE:-${DEFAULT_NAMESPACE}}"
RELEASE="${PROM_RELEASE:-${DEFAULT_RELEASE}}"
CHART="${DEFAULT_CHART}"
CHART_VERSION="${PROM_CHART_VERSION:-}"
OFFLINE_INSTALL="${OFFLINE_INSTALL:-false}"
PROM_CHART_DIR="${PROM_CHART_DIR:-}"
PROM_IMAGE_REGISTRY="${PROM_IMAGE_REGISTRY:-}"
DRY_RUN="${DRY_RUN:-false}"
FORCE="${FORCE:-false}"
LOG_LEVEL="${LOG_LEVEL:-${DEFAULT_LOG_LEVEL}}"
TIME_OUT_SECOND="${TIME_OUT_SECOND:-${DEFAULT_TIMEOUT}}"
PLATFORM="${PLATFORM:-}"
KUBECTL_CMD=""
VALUES_FILE=""

# Log file path
if [[ -w /tmp ]]; then
  UPGRADE_LOG_PATH="/tmp/prometheus_upgrade-$(date +'%Y-%m-%d_%H-%M-%S').log"
else
  UPGRADE_LOG_PATH="./prometheus_upgrade-$(date +'%Y-%m-%d_%H-%M-%S').log"
fi

###############################################################################
# Utility Functions
###############################################################################

log() {
  local level="$1"
  shift
  local message="$*"
  local timestamp
  timestamp=$(date +'%Y-%m-%dT%H:%M:%S%z')
  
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
  
  echo "[${level}][${timestamp}]: ${message}" | tee -a "${UPGRADE_LOG_PATH}"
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

installed() {
  command -v "$1" >/dev/null 2>&1
}

check_prerequisites() {
  if ! installed kubectl && ! installed oc; then
    error "kubectl or oc is required but not installed."
  fi
  
  if ! installed helm; then
    error "helm is required but not installed."
  fi
  
  # Detect platform if not set (e.g. by --platform)
  if [[ -z "${PLATFORM}" ]]; then
    if installed oc && oc cluster-info &>/dev/null; then
      PLATFORM="ocp"
      KUBECTL_CMD="oc"
    elif installed kubectl && kubectl cluster-info &>/dev/null; then
      PLATFORM="k8s"
      KUBECTL_CMD="kubectl"
    else
      error "Cannot connect to Kubernetes/OpenShift cluster. Please check your kubeconfig."
    fi
  else
    if [[ "${PLATFORM}" == "ocp" ]]; then
      KUBECTL_CMD="oc"
    else
      KUBECTL_CMD="kubectl"
    fi
  fi
  
  info "Platform: ${PLATFORM}"
}

init_log() {
  touch "${UPGRADE_LOG_PATH}" || error "Cannot create log file: ${UPGRADE_LOG_PATH}"
  info "Log file: ${UPGRADE_LOG_PATH}"
  debug "Script version: ${SCRIPT_VERSION}"
}

show_help() {
  cat <<EOF
${SCRIPT_NAME} - Prometheus Upgrade Script v${SCRIPT_VERSION}

Usage:
  ./${SCRIPT_NAME} [OPTIONS]

Options:
  --help              Show this help message
  --version           Show script version
  --platform PLATFORM Specify platform (k8s|ocp, default: auto-detect)
  --namespace NS      Kubernetes namespace (default: ${DEFAULT_NAMESPACE})
  --release RELEASE   Helm release name (default: ${DEFAULT_RELEASE})
  --chart-version VER Specify target chart version
  --offline           Use offline mode with local chart
  --chart-dir DIR     Path to local chart directory or .tgz file (for offline)
  --dry-run           Preview upgrade without executing
  --force             Force upgrade without confirmation
  --log-level LEVEL   Set log level: DEBUG, INFO, WARN, ERROR (default: ${DEFAULT_LOG_LEVEL})

Environment Variables:
  PLATFORM               Platform: k8s or ocp (default: auto-detect)
  PROM_KUBE_NAMESPACE    Kubernetes namespace (default: ${DEFAULT_NAMESPACE})
  PROM_RELEASE           Helm release name (default: ${DEFAULT_RELEASE})
  PROM_CHART_VERSION     Target chart version
  OFFLINE_INSTALL        Enable offline mode (true/false)
  PROM_CHART_DIR         Local chart directory or .tgz for offline mode
  PROM_IMAGE_REGISTRY    Private image registry (no trailing slash; used for K8s and OCP)
  LOG_LEVEL              Log level: DEBUG, INFO, WARN, ERROR

Examples:
  # Online upgrade to latest version
  ./${SCRIPT_NAME}

  # Online upgrade to specific version
  ./${SCRIPT_NAME} --chart-version 79.8.2

  # Offline upgrade
  ./${SCRIPT_NAME} --offline --chart-dir ./offline-media/charts/kube-prometheus-stack-79.8.2.tgz

  # Offline upgrade with private registry (K8s/OCP)
  PROM_IMAGE_REGISTRY=registry.example.com:5000 ./${SCRIPT_NAME} --offline --chart-dir ./offline-media/charts/kube-prometheus-stack-81.2.2.tgz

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
      --namespace)
        PROM_KUBE_NAMESPACE="$2"
        shift 2
        ;;
      --release)
        RELEASE="$2"
        shift 2
        ;;
      --chart-version)
        CHART_VERSION="$2"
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
      --dry-run)
        DRY_RUN=true
        shift
        ;;
      --force)
        FORCE=true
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

# Detect offline media
detect_offline_media() {
  if [[ "${OFFLINE_INSTALL}" != "true" ]]; then
    return 0
  fi
  
  if [[ -n "${PROM_CHART_DIR}" ]]; then
    return 0
  fi
  
  local possible_dirs=(
    "./offline-media/charts"
    "../offline-media/charts"
    "${SCRIPT_DIR}/../offline-media/charts"
    "${ROOT_DIR}/offline-media/charts"
  )
  
  for dir in "${possible_dirs[@]}"; do
    if [[ -d "${dir}" ]]; then
      local chart_file
      chart_file=$(find "${dir}" -maxdepth 1 -name "kube-prometheus-stack-*.tgz" -type f | head -1)
      if [[ -n "${chart_file}" ]]; then
        PROM_CHART_DIR="${chart_file}"
        info "Auto-detected chart: ${PROM_CHART_DIR}"
        return 0
      fi
      # Look for extracted chart directory (aligned with install.sh)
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

# Load images from offline media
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
      bash "${load_script}" --images-dir "${images_dir}" 2>&1 | tee -a "${UPGRADE_LOG_PATH}" || {
        warn "Failed to load images. You may need to load them manually."
      }
    fi
  else
    warn "load-images.sh not found, skipping image loading"
  fi
}

check_helm_release() {
  if ! helm status "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" &>/dev/null; then
    error "Helm release ${RELEASE} not found in namespace ${PROM_KUBE_NAMESPACE}.
Please install it first using install.sh"
  fi
  
  local current_version
  current_version=$(helm list -n "${PROM_KUBE_NAMESPACE}" -o json 2>/dev/null | \
    grep -oP '"chart":\s*"\K[^"]+' | grep "${RELEASE}" | head -1 || echo "")
  
  if [[ -n "${current_version}" ]]; then
    info "Current version: ${current_version}"
  fi
}

confirm_upgrade() {
  if [[ "${FORCE}" == "true" ]]; then
    return 0
  fi
  
  warn "This will upgrade Prometheus in your cluster."
  warn "Release: ${RELEASE}"
  warn "Namespace: ${PROM_KUBE_NAMESPACE}"
  
  if [[ -n "${CHART_VERSION}" ]]; then
    warn "Target version: ${CHART_VERSION}"
  else
    warn "Target version: latest available"
  fi
  
  echo -n "Are you sure you want to continue? (yes/no): "
  read -r response
  if [[ "${response}" != "yes" ]]; then
    info "Upgrade cancelled."
    exit 0
  fi
}

backup_configuration() {
  info "Backing up current configuration..."
  
  local backup_dir="/tmp/prometheus-backup-$(date +'%Y%m%d-%H%M%S')"
  mkdir -p "${backup_dir}"
  
  # Backup Helm values
  if helm get values "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" &>/dev/null; then
    helm get values "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" > "${backup_dir}/values.yaml" || true
    info "Backed up Helm values to: ${backup_dir}/values.yaml"
  fi
  
  # Backup current version
  helm list -n "${PROM_KUBE_NAMESPACE}" -o json > "${backup_dir}/releases.json" 2>/dev/null || true
  
  info "Configuration backed up to: ${backup_dir}"
}

# Generate OCP values file (reuse from install.sh logic)
generate_ocp_values() {
  VALUES_FILE="/tmp/prometheus-ocp-values-$(date +'%Y%m%d-%H%M%S').yaml"
  
  # Get current values and merge with OCP-specific settings
  helm get values "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" > "${VALUES_FILE}" 2>/dev/null || true
  
  # For simplicity, we'll use the existing values and let Helm handle the upgrade
  # In a production scenario, you might want to merge OCP-specific settings
  info "Using existing values for upgrade"
}

# Prepare chart directory for offline installation (aligned with install.sh)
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
    
    # Find the actual chart root directory (same logic as install.sh)
    # helm pull tgz may extract to kube-prometheus-stack/ (no version in dir name)
    local chart_root=""
    local chart_name_base="kube-prometheus-stack"
    
    if [[ -f "${chart_dir}/${chart_name_base}/Chart.yaml" ]] && [[ -d "${chart_dir}/${chart_name_base}/templates" ]]; then
      chart_root="${chart_dir}/${chart_name_base}"
    elif [[ -f "${chart_extracted}/Chart.yaml" ]] && [[ -d "${chart_extracted}/templates" ]]; then
      chart_root="${chart_extracted}"
    elif [[ -d "${chart_extracted}/${chart_name_base}" ]] && [[ -f "${chart_extracted}/${chart_name_base}/Chart.yaml" ]]; then
      chart_root="${chart_extracted}/${chart_name_base}"
    else
      while IFS= read -r f; do
        local d
        d=$(dirname "${f}")
        if [[ -d "${d}/templates" ]]; then
          chart_root="${d}"
          break
        fi
      done < <(find "${chart_dir}" -name "Chart.yaml" -type f 2>/dev/null | grep -v "/charts/")
      if [[ -z "${chart_root}" ]]; then
        local found_chart
        found_chart=$(find "${chart_dir}" -name "Chart.yaml" -type f 2>/dev/null | grep -v "/charts/" | head -1 | xargs dirname 2>/dev/null || echo "")
        [[ -n "${found_chart}" ]] && chart_root="${found_chart}"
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
  fi
  
  info "Using chart directory: ${PROM_CHART_DIR}"
}

online_upgrade() {
  info "Starting online upgrade..."
  
  # Update helm repo
  info "Updating Helm repository..."
  if [[ "${DRY_RUN}" != "true" ]]; then
    helm repo update prometheus-community 2>/dev/null || \
      error "Failed to update Helm repository. Check network connectivity."
  fi
  
  # Determine target version
  if [[ -z "${CHART_VERSION}" ]]; then
    CHART_VERSION=$(helm search repo "${CHART}" --versions --output json 2>/dev/null | \
      grep -oP '"version":\s*"\K[^"]+' | head -1 || echo "")
    if [[ -z "${CHART_VERSION}" ]]; then
      warn "Could not determine latest chart version, upgrading to latest"
      CHART_VERSION=""
    else
      info "Upgrading to chart version: ${CHART_VERSION}"
    fi
  fi
  
  # Build upgrade command
  local helm_args=(
    "--namespace" "${PROM_KUBE_NAMESPACE}"
    "--timeout" "${TIME_OUT_SECOND}"
    "--wait"
  )
  
  if [[ -n "${CHART_VERSION}" ]]; then
    helm_args+=("--version" "${CHART_VERSION}")
  fi
  
  # For OCP, use values file if needed
  if [[ "${PLATFORM}" == "ocp" ]]; then
    generate_ocp_values
    if [[ -f "${VALUES_FILE}" ]] && [[ -s "${VALUES_FILE}" ]]; then
      helm_args+=("-f" "${VALUES_FILE}")
    fi
  fi
  
  info "Upgrading ${RELEASE} (this may take several minutes)..."
  if [[ "${DRY_RUN}" == "true" ]]; then
    debug "Would run: helm upgrade ${RELEASE} ${CHART} ${helm_args[*]}"
    info "Dry-run mode: Skipping actual upgrade"
  else
    if helm upgrade "${RELEASE}" "${CHART}" "${helm_args[@]}" 2>&1 | tee -a "${UPGRADE_LOG_PATH}"; then
      info "Helm upgrade completed successfully"
    else
      error "Helm upgrade failed. Check logs for details."
    fi
  fi
}

offline_upgrade() {
  info "Starting offline upgrade..."
  
  if [[ -z "${PROM_CHART_DIR}" ]]; then
    error "PROM_CHART_DIR must be set for offline upgrade"
  fi
  
  # Prepare chart directory
  prepare_offline_chart
  
  # Setup image registry (no trailing slash - chart concatenates registry/repository:tag)
  local image_registry=""
  if [[ -n "${PROM_IMAGE_REGISTRY}" ]]; then
    image_registry="${PROM_IMAGE_REGISTRY%/}"
    info "Using image registry: ${image_registry}"
  fi
  
  # Build upgrade command
  local helm_args=(
    "--namespace" "${PROM_KUBE_NAMESPACE}"
    "--timeout" "${TIME_OUT_SECOND}"
    "--wait"
  )
  
  # For OCP, use values file
  if [[ "${PLATFORM}" == "ocp" ]]; then
    generate_ocp_values
    if [[ -f "${VALUES_FILE}" ]] && [[ -s "${VALUES_FILE}" ]]; then
      helm_args+=("-f" "${VALUES_FILE}")
    fi
  fi
  
  # Add image registry overrides (K8s and OCP; same components as install.sh)
  if [[ -n "${image_registry}" ]]; then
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
  
  info "Upgrading ${RELEASE} from local chart: ${PROM_CHART_DIR}"
  if [[ "${DRY_RUN}" == "true" ]]; then
    debug "Would run: helm upgrade ${RELEASE} ${PROM_CHART_DIR} ${helm_args[*]}"
    info "Dry-run mode: Skipping actual upgrade"
  else
    if helm upgrade "${RELEASE}" "${PROM_CHART_DIR}" "${helm_args[@]}" 2>&1 | tee -a "${UPGRADE_LOG_PATH}"; then
      info "Helm upgrade completed successfully"
    else
      error "Helm upgrade failed. Check logs for details."
    fi
  fi
}

verify_upgrade() {
  info "Verifying upgrade..."
  
  if [[ "${DRY_RUN}" == "true" ]]; then
    info "Dry-run mode: Skipping verification"
    return 0
  fi
  
  # Check Helm release status
  local status
  status=$(helm status "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" 2>/dev/null | grep ^STATUS: | awk '{print $2}' || echo "")
  if [[ "${status}" != "deployed" ]]; then
    error "Helm release status is '${status}', expected 'deployed'"
  fi
  info "Helm release status: ${status}"
  
  # Check pod status
  info "Checking pod status..."
  sleep 5  # Give pods time to restart
  local pod_count
  pod_count=$(${KUBECTL_CMD} get pods -n "${PROM_KUBE_NAMESPACE}" --no-headers 2>/dev/null | wc -l || echo "0")
  if [[ "${pod_count}" -gt 0 ]]; then
    info "Found ${pod_count} pod(s) in namespace ${PROM_KUBE_NAMESPACE}"
    ${KUBECTL_CMD} get pods -n "${PROM_KUBE_NAMESPACE}" | head -10
  fi
  
  # Show new version
  local new_version
  new_version=$(helm list -n "${PROM_KUBE_NAMESPACE}" -o json 2>/dev/null | \
    grep -oP '"chart":\s*"\K[^"]+' | grep "${RELEASE}" | head -1 || echo "")
  if [[ -n "${new_version}" ]]; then
    info "Upgraded to version: ${new_version}"
  fi
  
  info "Upgrade verification completed"
}

main() {
  parse_args "$@"
  
  init_log
  info "Prometheus Upgrade Script v${SCRIPT_VERSION}"
  
  if [[ "${DRY_RUN}" == "true" ]]; then
    info "DRY-RUN MODE: No changes will be made"
  fi
  
  check_prerequisites
  check_helm_release
  
  # Detect offline media if in offline mode
  if [[ "${OFFLINE_INSTALL}" == "true" ]]; then
    detect_offline_media
    
    if [[ -z "${PROM_CHART_DIR:-}" ]]; then
      error "PROM_CHART_DIR must be set for offline upgrade.
Or place charts in ./offline-media/charts/ directory."
    fi
  fi
  
  confirm_upgrade
  
  if [[ "${DRY_RUN}" != "true" ]]; then
    backup_configuration
  fi
  
  # Load images if in offline mode and requested
  if [[ "${OFFLINE_INSTALL}" == "true" ]]; then
    load_offline_images
  fi
  
  if [[ "${OFFLINE_INSTALL}" == "true" ]]; then
    offline_upgrade
  else
    online_upgrade
  fi
  
  verify_upgrade
  
  # Cleanup temporary files
  [[ -n "${VALUES_FILE}" ]] && [[ -f "${VALUES_FILE}" ]] && rm -f "${VALUES_FILE}" || true
  
  info "Upgrade completed successfully!"
  info "Next steps:"
  info "  1. Verify pods are running: ${KUBECTL_CMD} get pods -n ${PROM_KUBE_NAMESPACE}"
  info "  2. Check for any issues: ${KUBECTL_CMD} logs -n ${PROM_KUBE_NAMESPACE} -l app.kubernetes.io/name=prometheus"
  info "  3. Test monitoring to ensure everything works correctly"
}

main "$@"
