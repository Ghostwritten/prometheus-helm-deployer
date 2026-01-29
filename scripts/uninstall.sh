#!/usr/bin/env bash

###############################################################################
# Prometheus Uninstallation Script
#
# This script uninstalls Prometheus from a Kubernetes/OpenShift cluster.
#
# Usage:
# ./uninstall.sh [OPTIONS]
#
# Cleanup order: uninstall Helm / delete workloads first, wait for Pods to terminate,
# then delete PVCs (PVCs cannot be deleted while in use), then namespace.
#
# Options:
# --help                  Show this help message
# --namespace NAMESPACE   Kubernetes namespace (default: prometheus)
# --release RELEASE       Helm release name (default: prometheus)
# --keep-crds             Keep CRDs after uninstallation
# --keep-storageclass     Keep StorageClass resources
# --delete-pvcs           Delete all PVCs using this installation (dangerous!)
# --delete-namespace       Delete the namespace after cleanup (removes all remaining resources)
# --force                  Force uninstallation without confirmation
# --log-level LEVEL       Set log level (INFO, DEBUG, WARN, ERROR)
#
###############################################################################

set -euo pipefail

# Script metadata
readonly SCRIPT_NAME="uninstall.sh"
readonly SCRIPT_VERSION="1.0.0"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Default values
readonly DEFAULT_NAMESPACE="prometheus"
readonly DEFAULT_RELEASE="prometheus"
readonly DEFAULT_LOG_LEVEL="INFO"

# Global variables
PROM_KUBE_NAMESPACE="${PROM_KUBE_NAMESPACE:-${DEFAULT_NAMESPACE}}"
RELEASE="${PROM_RELEASE:-${DEFAULT_RELEASE}}"
KEEP_CRDS="${KEEP_CRDS:-false}"
KEEP_STORAGECLASS="${KEEP_STORAGECLASS:-false}"
DELETE_PVCS="${DELETE_PVCS:-false}"
DELETE_NAMESPACE="${DELETE_NAMESPACE:-false}"
FORCE="${FORCE:-false}"
LOG_LEVEL="${LOG_LEVEL:-${DEFAULT_LOG_LEVEL}}"
PLATFORM="${PLATFORM:-}"
KUBECTL_CMD=""

# Log file path
if [[ -w /tmp ]]; then
  UNINSTALL_LOG_PATH="/tmp/prometheus_uninstall-$(date +'%Y-%m-%d_%H-%M-%S').log"
else
  UNINSTALL_LOG_PATH="./prometheus_uninstall-$(date +'%Y-%m-%d_%H-%M-%S').log"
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
  
  echo "[${level}][${timestamp}]: ${message}" | tee -a "${UNINSTALL_LOG_PATH}"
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
    error "kubectl or oc is required but not installed. Please install it first."
  fi
  
  if ! installed helm; then
    error "helm is required but not installed. Please install helm first."
  fi
  
  # Detect platform
  if installed oc && oc cluster-info &>/dev/null; then
    PLATFORM="ocp"
    KUBECTL_CMD="oc"
  elif installed kubectl && kubectl cluster-info &>/dev/null; then
    PLATFORM="k8s"
    KUBECTL_CMD="kubectl"
  else
    error "Cannot connect to Kubernetes/OpenShift cluster. Please check your kubeconfig."
  fi
  
  info "Detected platform: ${PLATFORM}"
}

init_log() {
  touch "${UNINSTALL_LOG_PATH}" || error "Cannot create log file: ${UNINSTALL_LOG_PATH}"
  info "Log file: ${UNINSTALL_LOG_PATH}"
  debug "Script version: ${SCRIPT_VERSION}"
}

show_help() {
  cat <<EOF
${SCRIPT_NAME} - Prometheus Uninstallation Script v${SCRIPT_VERSION}

Usage:
  ./${SCRIPT_NAME} [OPTIONS]

Options:
  --help                  Show this help message
  --version               Show script version
  --namespace NAMESPACE   Kubernetes namespace (default: ${DEFAULT_NAMESPACE})
  --release RELEASE       Helm release name (default: ${DEFAULT_RELEASE})
  --keep-crds             Keep CRDs after uninstallation
  --keep-storageclass     Keep StorageClass resources
  --delete-pvcs           Delete all PVCs using this installation (dangerous!)
  --delete-namespace      Delete the namespace after cleanup (removes orphaned resources)
  --force                 Force uninstallation without confirmation
  --log-level LEVEL       Set log level: DEBUG, INFO, WARN, ERROR (default: ${DEFAULT_LOG_LEVEL})

Environment Variables:
  PROM_KUBE_NAMESPACE     Kubernetes namespace (default: ${DEFAULT_NAMESPACE})
  PROM_RELEASE            Helm release name (default: ${DEFAULT_RELEASE})
  KEEP_CRDS               Keep CRDs (true/false)
  KEEP_STORAGECLASS       Keep StorageClass (true/false)
  DELETE_PVCS             Delete PVCs (true/false, dangerous!)
  DELETE_NAMESPACE        Delete namespace after cleanup (true/false)
  FORCE                   Force uninstall (true/false)
  LOG_LEVEL               Log level: DEBUG, INFO, WARN, ERROR

Examples:
  # Standard uninstallation
  ./${SCRIPT_NAME}

  # Uninstall and delete PVCs (dangerous!)
  ./${SCRIPT_NAME} --delete-pvcs --force

  # Helm release missing (e.g. failed install): clean orphaned Jobs/Pods
  ./${SCRIPT_NAME} --force

  # Full cleanup including namespace
  ./${SCRIPT_NAME} --delete-pvcs --delete-namespace --force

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
      --namespace)
        PROM_KUBE_NAMESPACE="$2"
        shift 2
        ;;
      --release)
        RELEASE="$2"
        shift 2
        ;;
      --keep-crds)
        KEEP_CRDS=true
        shift
        ;;
      --keep-storageclass)
        KEEP_STORAGECLASS=true
        shift
        ;;
      --delete-pvcs)
        DELETE_PVCS=true
        shift
        ;;
      --delete-namespace)
        DELETE_NAMESPACE=true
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

check_helm_release() {
  if helm status "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" &>/dev/null; then
    return 0
  else
    warn "Helm release ${RELEASE} not found in namespace ${PROM_KUBE_NAMESPACE}"
    return 1
  fi
}

confirm_uninstall() {
  if [[ "${FORCE}" == "true" ]]; then
    return 0
  fi
  
  warn "This will uninstall Prometheus from your cluster."
  warn "Release: ${RELEASE}"
  warn "Namespace: ${PROM_KUBE_NAMESPACE}"
  
  if [[ "${DELETE_PVCS}" == "true" ]]; then
    warn "WARNING: All PVCs will be deleted! This will cause data loss!"
  fi
  
  if [[ "${DELETE_NAMESPACE}" == "true" ]]; then
    warn "WARNING: Namespace ${PROM_KUBE_NAMESPACE} will be deleted (all remaining resources removed)!"
  fi
  
  if [[ "${KEEP_CRDS}" != "true" ]]; then
    warn "CRDs will be deleted"
  fi
  
  if [[ "${KEEP_STORAGECLASS}" != "true" ]]; then
    warn "StorageClass resources will be deleted"
  fi
  
  echo -n "Are you sure you want to continue? (yes/no): "
  read -r response
  if [[ "${response}" != "yes" ]]; then
    info "Uninstallation cancelled."
    exit 0
  fi
}

list_pvcs() {
  info "Checking for PVCs in namespace ${PROM_KUBE_NAMESPACE}..."
  local pvc_count
  pvc_count=$(${KUBECTL_CMD} get pvc -n "${PROM_KUBE_NAMESPACE}" --no-headers 2>/dev/null | wc -l || echo "0")
  
  if [[ "${pvc_count}" -gt 0 ]]; then
    warn "Found ${pvc_count} PVC(s) in namespace ${PROM_KUBE_NAMESPACE}"
    ${KUBECTL_CMD} get pvc -n "${PROM_KUBE_NAMESPACE}" || true
    if [[ "${DELETE_PVCS}" != "true" ]]; then
      info "PVCs will remain but become unusable. Use --delete-pvcs to delete them."
    fi
  else
    info "No PVCs found in namespace ${PROM_KUBE_NAMESPACE}"
  fi
}

# Wait for Pods in namespace to terminate so PVCs can be released (max 120s).
wait_for_pods_terminated() {
  local max_wait=120
  local interval=5
  local elapsed=0
  
  info "Waiting for Pods in ${PROM_KUBE_NAMESPACE} to terminate (max ${max_wait}s)..."
  while [[ ${elapsed} -lt ${max_wait} ]]; do
    local pod_count
    pod_count=$(${KUBECTL_CMD} get pods -n "${PROM_KUBE_NAMESPACE}" --no-headers 2>/dev/null | wc -l || echo "0")
    if [[ "${pod_count}" -eq 0 ]]; then
      info "All Pods terminated."
      return 0
    fi
    info "  ${pod_count} pod(s) still present, waiting ${interval}s..."
    sleep "${interval}"
    elapsed=$((elapsed + interval))
  done
  
  warn "Some Pods may still be terminating; PVC deletion might fail or hang."
}

delete_pvcs() {
  if [[ "${DELETE_PVCS}" != "true" ]]; then
    return 0
  fi
  
  warn "Deleting PVCs in namespace ${PROM_KUBE_NAMESPACE}..."
  local deleted=0
  local pvcs
  pvcs=$(${KUBECTL_CMD} get pvc -n "${PROM_KUBE_NAMESPACE}" -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || echo "")
  
  if [[ -z "${pvcs}" ]]; then
    info "No PVCs to delete"
    return 0
  fi
  
  while IFS= read -r pvc_name; do
    if [[ -n "${pvc_name}" ]]; then
      local out ret
      out=$(${KUBECTL_CMD} delete pvc "${pvc_name}" -n "${PROM_KUBE_NAMESPACE}" --ignore-not-found --timeout=60s 2>&1)
      ret=$?
      echo "${out}" | tee -a "${UNINSTALL_LOG_PATH}"
      if [[ ${ret} -eq 0 ]]; then
        info "Deleted PVC: ${pvc_name}"
        ((deleted++))
      else
        warn "Failed or timeout deleting PVC: ${pvc_name} (may still be in use)"
      fi
    fi
  done <<< "${pvcs}"
  
  info "Deleted ${deleted} PVC(s)"
}

uninstall_helm_release() {
  info "Uninstalling Helm release: ${RELEASE}"
  
  if helm uninstall "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" --wait --timeout 5m 2>&1 | tee -a "${UNINSTALL_LOG_PATH}"; then
    info "Helm release uninstalled successfully"
  else
    warn "Helm uninstall may have failed or release was already removed"
  fi
}

# Delete orphaned resources in namespace when Helm release is missing (e.g. failed/partial install).
# Deletes resources with label app.kubernetes.io/instance=RELEASE (set by Helm).
delete_orphaned_resources() {
  info "Cleaning up orphaned resources in namespace ${PROM_KUBE_NAMESPACE} (label app.kubernetes.io/instance=${RELEASE})..."
  
  local label_selector="app.kubernetes.io/instance=${RELEASE}"
  local deleted_any=false

  for kind in job deployment statefulset daemonset replicaset pod service configmap secret serviceaccount; do
    local count
    count=$(${KUBECTL_CMD} get "${kind}" -n "${PROM_KUBE_NAMESPACE}" -l "${label_selector}" --no-headers 2>/dev/null | wc -l || echo "0")
    if [[ "${count}" -gt 0 ]]; then
      if ${KUBECTL_CMD} delete "${kind}" -n "${PROM_KUBE_NAMESPACE}" -l "${label_selector}" --ignore-not-found --timeout=60s 2>&1 | tee -a "${UNINSTALL_LOG_PATH}"; then
        info "Deleted ${kind}(s) with label ${label_selector}"
        deleted_any=true
      fi
    fi
  done

  # Also delete by release=RELEASE (Helm 2 / older charts)
  local release_selector="release=${RELEASE}"
  for kind in job deployment statefulset daemonset pod service configmap secret serviceaccount; do
    local count
    count=$(${KUBECTL_CMD} get "${kind}" -n "${PROM_KUBE_NAMESPACE}" -l "${release_selector}" --no-headers 2>/dev/null | wc -l || echo "0")
    if [[ "${count}" -gt 0 ]]; then
      if ${KUBECTL_CMD} delete "${kind}" -n "${PROM_KUBE_NAMESPACE}" -l "${release_selector}" --ignore-not-found --timeout=60s 2>&1 | tee -a "${UNINSTALL_LOG_PATH}"; then
        info "Deleted ${kind}(s) with label ${release_selector}"
        deleted_any=true
      fi
    fi
  done

  if [[ "${deleted_any}" == "true" ]]; then
    info "Orphaned resources cleanup completed. Waiting for resources to terminate..."
    sleep 5
  else
    debug "No orphaned resources found with release labels"
  fi
}

delete_crds() {
  if [[ "${KEEP_CRDS}" == "true" ]]; then
    info "Keeping CRDs as requested"
    return 0
  fi
  
  info "Deleting CRDs..."
  local crds=(
    "alertmanagers.monitoring.coreos.com"
    "podmonitors.monitoring.coreos.com"
    "probes.monitoring.coreos.com"
    "prometheuses.monitoring.coreos.com"
    "prometheusrules.monitoring.coreos.com"
    "servicemonitors.monitoring.coreos.com"
    "thanosrulers.monitoring.coreos.com"
  )
  
  for crd in "${crds[@]}"; do
    if ${KUBECTL_CMD} get crd "${crd}" &>/dev/null; then
      if ${KUBECTL_CMD} delete crd "${crd}" --ignore-not-found &>/dev/null; then
        info "Deleted CRD: ${crd}"
      else
        warn "Failed to delete CRD: ${crd} (may have dependent resources)"
      fi
    else
      debug "CRD ${crd} not found, skipping"
    fi
  done
}

delete_storageclasses() {
  if [[ "${KEEP_STORAGECLASS}" == "true" ]]; then
    info "Keeping StorageClass resources as requested"
    return 0
  fi
  
  info "Checking for StorageClass resources..."
  # Note: Prometheus doesn't create StorageClass, but we check anyway
  local sc_list
  sc_list=$(${KUBECTL_CMD} get storageclass -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || echo "")
  
  if [[ -z "${sc_list}" ]]; then
    info "No StorageClass resources to delete"
    return 0
  fi
  
  # Only delete if they were created by this installation (check labels)
  info "StorageClass resources are typically not created by Prometheus installation"
  info "Skipping StorageClass deletion"
}

cleanup_namespace() {
  info "Checking namespace: ${PROM_KUBE_NAMESPACE}"
  
  # --delete-namespace: force delete namespace (removes all remaining resources)
  if [[ "${DELETE_NAMESPACE}" == "true" ]]; then
    info "Deleting namespace ${PROM_KUBE_NAMESPACE} (--delete-namespace)..."
    local delete_output
    delete_output=$(${KUBECTL_CMD} delete namespace "${PROM_KUBE_NAMESPACE}" --ignore-not-found --timeout=120s 2>&1) || true
    echo "${delete_output}" | tee -a "${UNINSTALL_LOG_PATH}"
    if ${KUBECTL_CMD} get namespace "${PROM_KUBE_NAMESPACE}" &>/dev/null; then
      warn "Namespace ${PROM_KUBE_NAMESPACE} still exists (may be Terminating or stuck; check finalizers)"
    else
      info "Namespace ${PROM_KUBE_NAMESPACE} deleted or not found"
    fi
    return 0
  fi

  # Check if namespace has any remaining resources
  local resource_count
  resource_count=$(${KUBECTL_CMD} get all -n "${PROM_KUBE_NAMESPACE}" --no-headers 2>/dev/null | wc -l || echo "0")
  
  if [[ "${resource_count}" -eq 0 ]]; then
    info "Namespace ${PROM_KUBE_NAMESPACE} appears to be empty"
    if [[ "${FORCE}" != "true" ]]; then
      echo -n "Do you want to delete the namespace? (yes/no): "
      read -r response
    else
      response="no"  # Don't auto-delete namespace even with --force
    fi
    
    if [[ "${response}" == "yes" ]]; then
      if ${KUBECTL_CMD} delete namespace "${PROM_KUBE_NAMESPACE}" --ignore-not-found &>/dev/null; then
        info "Deleted namespace: ${PROM_KUBE_NAMESPACE}"
      fi
    fi
  else
    info "Namespace ${PROM_KUBE_NAMESPACE} still contains resources, not deleting"
    ${KUBECTL_CMD} get all -n "${PROM_KUBE_NAMESPACE}" | head -10
    info "To remove everything including the namespace, run: ./${SCRIPT_NAME} --delete-pvcs --delete-namespace --force"
  fi
}

cleanup_node_labels() {
  info "Cleaning up node labels..."
  
  # Find nodes with prometheus.node=enable label
  local labeled_nodes
  labeled_nodes=$(${KUBECTL_CMD} get nodes -l prometheus.node=enable -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || echo "")
  
  if [[ -z "${labeled_nodes}" ]]; then
    info "No nodes found with prometheus.node=enable label"
    return 0
  fi
  
  local removed=0
  while IFS= read -r node_name; do
    if [[ -n "${node_name}" ]]; then
      if ${KUBECTL_CMD} label node "${node_name}" prometheus.node- &>/dev/null; then
        info "Removed label from node: ${node_name}"
        removed=$((removed + 1))
      fi
    fi
  done <<< "${labeled_nodes}"
  
  if [[ ${removed} -gt 0 ]]; then
    info "Removed labels from ${removed} node(s)"
  fi
}

verify_uninstall() {
  info "Verifying uninstallation..."
  
  if helm status "${RELEASE}" -n "${PROM_KUBE_NAMESPACE}" &>/dev/null; then
    warn "Helm release ${RELEASE} still exists"
    return 1
  fi
  
  local pod_count
  pod_count=$(${KUBECTL_CMD} get pods -n "${PROM_KUBE_NAMESPACE}" --no-headers 2>/dev/null | wc -l || echo "0")
  
  if [[ "${pod_count}" -gt 0 ]]; then
    warn "Found ${pod_count} pod(s) still running in namespace ${PROM_KUBE_NAMESPACE}"
    return 1
  fi
  
  info "Uninstallation verified successfully"
  return 0
}

main() {
  parse_args "$@"
  
  init_log
  info "Prometheus Uninstallation Script v${SCRIPT_VERSION}"
  
  check_prerequisites
  confirm_uninstall
  
  # Order follows K8s/OCP cleanup: remove workloads first, then PVCs, then namespace.
  # PVCs cannot be deleted while Pods (StatefulSet/Deployment) are still using them.
  if ! check_helm_release; then
    warn "Helm release not found. Proceeding with cleanup of remaining resources..."
    list_pvcs
    delete_orphaned_resources
    wait_for_pods_terminated
    delete_pvcs
  else
    list_pvcs
    uninstall_helm_release
    wait_for_pods_terminated
    delete_pvcs
  fi
  
  delete_storageclasses
  delete_crds
  cleanup_node_labels
  cleanup_namespace
  
  if verify_uninstall; then
    info "Uninstallation completed successfully!"
  else
    warn "Uninstallation completed with warnings. Please check the logs."
  fi
  
  info "Next steps:"
  info "  1. Verify all resources are removed: ${KUBECTL_CMD} get all -n ${PROM_KUBE_NAMESPACE}"
  if [[ "${KEEP_CRDS}" != "true" ]]; then
    info "  2. Verify CRDs are removed: ${KUBECTL_CMD} get crd | grep monitoring"
  fi
  if [[ "${DELETE_PVCS}" == "true" ]]; then
    info "  3. Verify PVCs are removed: ${KUBECTL_CMD} get pvc -n ${PROM_KUBE_NAMESPACE}"
  fi
  if [[ "${DELETE_NAMESPACE}" == "true" ]]; then
    info "  4. Verify namespace is removed: ${KUBECTL_CMD} get ns ${PROM_KUBE_NAMESPACE}"
  fi
}

main "$@"
