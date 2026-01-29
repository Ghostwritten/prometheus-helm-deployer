#!/usr/bin/env bash

###############################################################################
# Prometheus Offline Media Download Script
#
# This script downloads all required media (Helm charts and Docker images)
# for offline installation of Prometheus.
#
# Usage:
# ./download.sh [OPTIONS]
#
# Options:
# --help              Show this help message
# --version           Show script version
# --chart-version VER Chart version to download (default: latest)
# --output-dir DIR    Output directory (default: ./offline-media)
# --pack              Pack all media into tar.gz after download
# --log-level LEVEL   Set log level (DEBUG, INFO, WARN, ERROR)
# --resume            Enable resume mode: skip verified existing files (default)
# --force             Force re-download all media, ignore existing files
#
# Features:
# - Resume support: Skips files that already exist and pass verification
# - Checksum verification: Generates SHA256 checksums for all downloaded files
# - Cross-platform: Supports both Linux (sha256sum) and macOS (shasum)
#
###############################################################################

set -euo pipefail

# Script metadata
readonly SCRIPT_NAME="download.sh"
readonly SCRIPT_VERSION="1.0.0"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Default values
readonly DEFAULT_REPO="https://prometheus-community.github.io/helm-charts"
readonly DEFAULT_CHART="prometheus-community/kube-prometheus-stack"
readonly DEFAULT_OUTPUT_DIR="./offline-media"
readonly DEFAULT_LOG_LEVEL="INFO"

# Global variables
CHART_VERSION="${CHART_VERSION:-}"
OUTPUT_DIR="${OUTPUT_DIR:-${DEFAULT_OUTPUT_DIR}}"
PACK_MEDIA="${PACK_MEDIA:-false}"
LOG_LEVEL="${LOG_LEVEL:-${DEFAULT_LOG_LEVEL}}"
CONTAINER_TOOL=""
RESUME="${RESUME:-true}"  # Default to resume mode (skip if exists and verified)
# Associative array to store checksums from manifest file
declare -A CHECKSUMS_MAP

# Log file path
if [[ -w /tmp ]]; then
  DOWNLOAD_LOG_PATH="/tmp/prometheus_download-$(date +'%Y-%m-%d_%H-%M-%S').log"
else
  DOWNLOAD_LOG_PATH="./prometheus_download-$(date +'%Y-%m-%d_%H-%M-%S').log"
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
  
  echo "[${level}][${timestamp}]: ${message}" | tee -a "${DOWNLOAD_LOG_PATH}" >&2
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
  local missing_tools=()
  
  if ! installed helm; then
    missing_tools+=("helm")
    warn "helm is not installed. Installation instructions:"
    warn "  Linux: curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash"
    warn "  macOS: brew install helm"
    warn "  Or visit: https://helm.sh/docs/intro/install/"
  fi
  
  # Check for container tool
  if installed docker; then
    CONTAINER_TOOL="docker"
  elif installed podman; then
    CONTAINER_TOOL="podman"
  else
    missing_tools+=("docker or podman")
    warn "Neither docker nor podman is installed. Installation instructions:"
    warn "  docker: https://docs.docker.com/get-docker/"
    warn "  podman: https://podman.io/getting-started/installation"
  fi
  
  if [[ ${#missing_tools[@]} -gt 0 ]]; then
    error "Missing required tools: ${missing_tools[*]}

Please install the missing tools before running this script."
  fi
  
  info "Using container tool: ${CONTAINER_TOOL}"
}

init_log() {
  touch "${DOWNLOAD_LOG_PATH}" || error "Cannot create log file: ${DOWNLOAD_LOG_PATH}"
  info "Log file: ${DOWNLOAD_LOG_PATH}"
  debug "Script version: ${SCRIPT_VERSION}"
}

show_help() {
  cat <<EOF
${SCRIPT_NAME} - Prometheus Offline Media Download Script v${SCRIPT_VERSION}

Usage:
  ./${SCRIPT_NAME} [OPTIONS]

Options:
  --help              Show this help message
  --version           Show script version
  --chart-version VER Chart version to download (omit to use current latest from repository)
  --output-dir DIR    Output directory (default: ${DEFAULT_OUTPUT_DIR})
  --pack              Pack all media into tar.gz after download
  --log-level LEVEL   Set log level: DEBUG, INFO, WARN, ERROR (default: ${DEFAULT_LOG_LEVEL})
  --resume            Enable resume mode: skip files that already exist and are verified (default)
  --force             Force re-download all media, even if files already exist

Description:
  This script downloads the Helm chart and all Docker images required for
  offline installation of Prometheus. Omit --chart-version to use the current
  latest chart from the Helm repository.

  Resume Mode (default):
    By default, the script will skip downloading files that already exist and
    pass verification (checksum match or integrity check). This allows you to
    resume interrupted downloads or re-run the script without re-downloading
    existing media. Use --force to disable this behavior.

  Checksums:
    After downloading, a checksums manifest (manifests/checksums.txt) is
    generated for verification. On subsequent runs, files are verified against
    this manifest before skipping. The script supports both Linux (sha256sum)
    and macOS (shasum -a 256).

  Output structure:
    \${OUTPUT_DIR}/
    ├── charts/
    │   └── kube-prometheus-stack-\${VERSION}.tgz
    ├── images/
    │   ├── *.tar (Docker images)
    │   ├── images.list
    │   └── checksums.txt   (SHA256 of each .tar; verify with: cd images && sha256sum -c checksums.txt)
    ├── manifests/
    │   ├── VERSION
    │   └── checksums.txt   (SHA256 of charts + images)
    └── README.md

Examples:
  # Download latest version (resume mode enabled by default)
  ./${SCRIPT_NAME}

  # Download specific version and pack
  ./${SCRIPT_NAME} --chart-version 81.2.2 --pack

  # Custom output directory
  ./${SCRIPT_NAME} --output-dir /path/to/offline-media

  # Force re-download all media (ignore existing files)
  ./${SCRIPT_NAME} --force

  # Explicitly enable resume mode (same as default)
  ./${SCRIPT_NAME} --resume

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
      --chart-version)
        CHART_VERSION="$2"
        shift 2
        ;;
      --output-dir)
        OUTPUT_DIR="$2"
        shift 2
        ;;
      --pack)
        PACK_MEDIA=true
        shift
        ;;
      --log-level)
        LOG_LEVEL="$2"
        shift 2
        ;;
      --resume)
        RESUME=true
        shift
        ;;
      --force)
        RESUME=false
        shift
        ;;
      *)
        error "Unknown option: $1. Use --help for usage information."
        ;;
    esac
  done
}

# Get chart version from Helm repo
get_chart_version() {
  if [[ -n "${CHART_VERSION}" ]]; then
    echo "${CHART_VERSION}"
    return 0
  fi
  
  # Get latest from Helm repo
  info "Fetching latest chart version from Helm repository..."
  helm repo add prometheus-community "${DEFAULT_REPO}" &>/dev/null || true
  helm repo update prometheus-community &>/dev/null || true
  
  local latest_version
  latest_version=$(helm search repo "${DEFAULT_CHART}" --versions --output json 2>/dev/null | \
    grep -oP '"version":\s*"\K[^"]+' | head -1 || echo "")
  
  if [[ -n "${latest_version}" ]]; then
    echo "${latest_version}"
  else
    error "Could not determine chart version. Please specify with --chart-version"
  fi
}

# Get relative path from OUTPUT_DIR (cross-platform)
# Returns relative path, or just the filename if paths are unrelated
get_relative_path() {
  local full_path="$1"
  local base_dir="$2"
  
  # Try realpath first (Linux/GNU coreutils)
  if command -v realpath >/dev/null 2>&1; then
    realpath --relative-to="${base_dir}" "${full_path}" 2>/dev/null && return 0
  fi
  
  # Fallback: manual calculation
  # Remove base_dir prefix if present
  if [[ "${full_path}" == "${base_dir}"* ]]; then
    echo "${full_path#${base_dir}/}"
  else
    # If not a subpath, return just the basename
    basename "${full_path}"
  fi
}

# Compute SHA256 checksum of a file (cross-platform)
# Returns the SHA256 hash (first column only)
compute_sha256_file() {
  local file_path="$1"
  
  if [[ ! -f "${file_path}" ]]; then
    return 1
  fi
  
  # Try sha256sum first (Linux), fallback to shasum -a 256 (macOS)
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "${file_path}" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "${file_path}" | cut -d' ' -f1
  else
    error "Neither sha256sum nor shasum found. Cannot compute checksums."
  fi
}

# Get expected checksum from loaded manifest
# Returns the expected hash if found, empty string otherwise
get_expected_checksum() {
  local relative_path="$1"
  echo "${CHECKSUMS_MAP["${relative_path}"]:-}"
}

# Load checksums from manifest file into memory
load_checksums_manifest() {
  local checksum_file="${OUTPUT_DIR}/manifests/checksums.txt"
  
  # Clear existing map
  CHECKSUMS_MAP=()
  
  if [[ ! -f "${checksum_file}" ]]; then
    debug "No checksums manifest found at ${checksum_file}"
    return 0
  fi
  
  debug "Loading checksums from ${checksum_file}"
  
  # Read checksums file: format is "SHA256  path" (path relative to OUTPUT_DIR)
  while IFS= read -r line; do
    # Skip empty lines and comments
    [[ -z "${line}" ]] && continue
    [[ "${line}" =~ ^[[:space:]]*# ]] && continue
    
    # Parse: hash (first field) and path (rest, after first space)
    local hash
    hash=$(echo "${line}" | awk '{print $1}')
    local path
    path=$(echo "${line}" | awk '{$1=""; print $0}' | sed 's/^[[:space:]]*//')
    
    if [[ -n "${hash}" ]] && [[ -n "${path}" ]]; then
      CHECKSUMS_MAP["${path}"]="${hash}"
      debug "Loaded checksum for ${path}: ${hash}"
    fi
  done < "${checksum_file}"
  
  info "Loaded ${#CHECKSUMS_MAP[@]} checksum(s) from manifest"
}

# Check if chart file should be skipped (exists and verified)
# Returns 0 if should skip, 1 if should download
should_skip_chart() {
  local chart_file="$1"
  
  if [[ "${RESUME}" != "true" ]]; then
    return 1  # Force mode: don't skip
  fi
  
  if [[ ! -f "${chart_file}" ]]; then
    return 1  # File doesn't exist: download
  fi
  
  # Get relative path from OUTPUT_DIR
  local relative_path
  relative_path=$(get_relative_path "${chart_file}" "${OUTPUT_DIR}")
  
  # Check if we have checksum in manifest
  local expected_hash
  expected_hash=$(get_expected_checksum "${relative_path}")
  
  if [[ -n "${expected_hash}" ]]; then
    # Verify against manifest
    local actual_hash
    actual_hash=$(compute_sha256_file "${chart_file}")
    if [[ "${actual_hash}" == "${expected_hash}" ]]; then
      info "Chart file exists and checksum verified: ${chart_file}"
      return 0  # Skip: checksum matches
    else
      warn "Chart file checksum mismatch. Expected: ${expected_hash}, Got: ${actual_hash}"
      return 1  # Download: checksum mismatch
    fi
  else
    # No manifest: fallback to tar integrity check
    if tar -tzf "${chart_file}" &>/dev/null; then
      info "Chart file exists and integrity verified (no checksum manifest): ${chart_file}"
      return 0  # Skip: integrity OK
    else
      warn "Chart file exists but integrity check failed: ${chart_file}"
      return 1  # Download: integrity failed
    fi
  fi
}

# Check if image file should be skipped (exists and verified)
# Returns 0 if should skip, 1 if should download
should_skip_image() {
  local image_file="$1"
  
  if [[ "${RESUME}" != "true" ]]; then
    return 1  # Force mode: don't skip
  fi
  
  if [[ ! -f "${image_file}" ]]; then
    return 1  # File doesn't exist: download
  fi
  
  # Get relative path from OUTPUT_DIR
  local relative_path
  relative_path=$(get_relative_path "${image_file}" "${OUTPUT_DIR}")
  
  # Check if we have checksum in manifest
  local expected_hash
  expected_hash=$(get_expected_checksum "${relative_path}")
  
  if [[ -n "${expected_hash}" ]]; then
    # Verify against manifest
    local actual_hash
    actual_hash=$(compute_sha256_file "${image_file}")
    if [[ "${actual_hash}" == "${expected_hash}" ]]; then
      return 0  # Skip: checksum matches
    else
      return 2  # Re-download: checksum mismatch (caller will log reason)
    fi
  else
    # No manifest entry: for consistency, don't skip (re-download to ensure we have checksum)
    return 1  # Download: no checksum to verify
  fi
}

# Update checksums manifest file
# Generates checksums for all files in charts/ and images/ directories
update_checksums_manifest() {
  local checksum_file="${OUTPUT_DIR}/manifests/checksums.txt"
  
  info "Generating checksums manifest..."
  
  # Determine which checksum tool to use
  local checksum_cmd=""
  if command -v sha256sum >/dev/null 2>&1; then
    checksum_cmd="sha256sum"
  elif command -v shasum >/dev/null 2>&1; then
    checksum_cmd="shasum -a 256"
  else
    error "Neither sha256sum nor shasum found. Cannot generate checksums."
  fi
  
  # Create temporary file for checksums
  local temp_checksum
  temp_checksum=$(mktemp)
  
  # Generate checksums for charts
  if [[ -d "${OUTPUT_DIR}/charts" ]]; then
    while IFS= read -r file; do
      [[ -z "${file}" ]] && continue
      local relative_path
      relative_path=$(get_relative_path "${file}" "${OUTPUT_DIR}")
      local hash
      hash=$(compute_sha256_file "${file}")
      echo "${hash}  ${relative_path}" >> "${temp_checksum}"
    done < <(find "${OUTPUT_DIR}/charts" -type f -name "*.tgz" 2>/dev/null)
  fi
  
  # Generate checksums for images
  if [[ -d "${OUTPUT_DIR}/images" ]]; then
    while IFS= read -r file; do
      [[ -z "${file}" ]] && continue
      local relative_path
      relative_path=$(get_relative_path "${file}" "${OUTPUT_DIR}")
      local hash
      hash=$(compute_sha256_file "${file}")
      echo "${hash}  ${relative_path}" >> "${temp_checksum}"
    done < <(find "${OUTPUT_DIR}/images" -type f -name "*.tar" 2>/dev/null)
  fi
  
  # Sort and write to manifest file
  sort "${temp_checksum}" > "${checksum_file}"
  rm -f "${temp_checksum}"
  
  local checksum_count
  checksum_count=$(wc -l < "${checksum_file}" 2>/dev/null || echo "0")
  info "Checksums manifest updated: ${checksum_count} file(s)"
  debug "Checksums manifest: ${checksum_file}"
  
  # Also write images-only checksums for standalone verification of images/
  update_images_checksums
}

# Write images/checksums.txt (only .tar files, basename-only paths)
# So that: cd images && sha256sum -c checksums.txt  works for verifying images in isolation
update_images_checksums() {
  local images_dir="${OUTPUT_DIR}/images"
  local images_checksum_file="${images_dir}/checksums.txt"
  
  if [[ ! -d "${images_dir}" ]]; then
    return 0
  fi
  
  local temp_checksum
  temp_checksum=$(mktemp)
  
  while IFS= read -r file; do
    [[ -z "${file}" ]] && continue
    local hash
    hash=$(compute_sha256_file "${file}")
    local basename_file
    basename_file=$(basename "${file}")
    echo "${hash}  ${basename_file}" >> "${temp_checksum}"
  done < <(find "${images_dir}" -type f -name "*.tar" 2>/dev/null | sort)
  
  if [[ -s "${temp_checksum}" ]]; then
    mv "${temp_checksum}" "${images_checksum_file}"
    debug "Images checksums written: ${images_checksum_file}"
  else
    rm -f "${temp_checksum}"
    rm -f "${images_checksum_file}"
  fi
}

# Create media directory structure
create_media_structure() {
  info "Creating media directory structure..."
  
  mkdir -p "${OUTPUT_DIR}/charts"
  mkdir -p "${OUTPUT_DIR}/images"
  mkdir -p "${OUTPUT_DIR}/manifests"
  
  info "Media directory: ${OUTPUT_DIR}"
}

# Validate chart version exists
validate_chart_version() {
  local version="$1"
  
  # Add and update repo
  helm repo add prometheus-community "${DEFAULT_REPO}" &>/dev/null || true
  helm repo update prometheus-community &>/dev/null || true
  
  # Check if version exists
  local available_versions
  available_versions=$(helm search repo "${DEFAULT_CHART}" --versions --output json 2>/dev/null | \
    grep -oP '"version":\s*"\K[^"]+' || echo "")
  
  if echo "${available_versions}" | grep -qFx "${version}"; then
    return 0
  fi
  
  warn "Chart version ${version} may not be available."
  warn "Available versions (showing first 10):"
  echo "${available_versions}" | head -10 | while read -r v; do
    [[ -n "${v}" ]] && warn "  - ${v}"
  done
  
  return 1
}

# Download Helm chart
download_chart() {
  local version="$1"
  local chart_file="${OUTPUT_DIR}/charts/kube-prometheus-stack-${version}.tgz"
  
  # Check if we should skip (resume mode)
  if should_skip_chart "${chart_file}"; then
    info "[RESUME] Skipping chart (already present and verified): ${chart_file}"
    return 0
  fi
  
  info "[DOWNLOAD] Downloading Helm chart version ${version}..."
  
  # Add repo if not exists
  if ! helm repo list | grep -q "prometheus-community"; then
    info "Adding Helm repository: ${DEFAULT_REPO}"
    helm repo add prometheus-community "${DEFAULT_REPO}" || \
      error "Failed to add Helm repository"
  fi
  
  # Update repo
  info "Updating Helm repository..."
  helm repo update prometheus-community || \
    error "Failed to update Helm repository"
  
  # Download chart
  info "Downloading chart to: ${chart_file}"
  if helm pull "${DEFAULT_CHART}" --version "${version}" --destination "${OUTPUT_DIR}/charts" 2>&1 | tee -a "${DOWNLOAD_LOG_PATH}"; then
    # Find the downloaded file (may have different naming)
    local downloaded_file
    downloaded_file=$(find "${OUTPUT_DIR}/charts" -name "kube-prometheus-stack-*.tgz" -type f | head -1)
    
    if [[ -n "${downloaded_file}" ]]; then
      # Rename to expected name if different
      if [[ "${downloaded_file}" != "${chart_file}" ]]; then
        mv "${downloaded_file}" "${chart_file}"
        info "Renamed chart file to: ${chart_file}"
      fi
      info "Chart downloaded successfully: ${chart_file}"
    else
      error "Chart downloaded but file not found in expected location"
    fi
  else
    error "Failed to download chart"
  fi
  
  # Verify chart
  if [[ -f "${chart_file}" ]]; then
    local chart_size
    chart_size=$(du -h "${chart_file}" | cut -f1)
    info "Chart size: ${chart_size}"
    
    # Verify chart integrity
    if tar -tzf "${chart_file}" &>/dev/null; then
      info "Chart integrity verified"
    else
      error "Chart file appears to be corrupted: ${chart_file}"
    fi
  else
    error "Chart file not found: ${chart_file}"
  fi
}

# Extract image information from chart using helm template
# Renders the chart to manifests and parses "image:" lines so we get
# the exact image references that would be used, regardless of values structure.
extract_images_from_chart() {
  local chart_file="$1"
  local temp_dir
  temp_dir=$(mktemp -d)
  local rendered_file
  rendered_file=$(mktemp)
  
  # Extract chart
  tar -xzf "${chart_file}" -C "${temp_dir}" || { rm -rf "${temp_dir}" "${rendered_file}"; error "Failed to extract chart"; }
  
  # Find chart root: directory with Chart.yaml and templates/
  # kube-prometheus-stack tgz may extract to kube-prometheus-stack/ or kube-prometheus-stack/kube-prometheus-stack/
  local chart_root=""
  local top_dir
  top_dir=$(find "${temp_dir}" -maxdepth 1 -type d ! -path "${temp_dir}" | head -1)
  if [[ -z "${top_dir}" ]]; then
    rm -rf "${temp_dir}" "${rendered_file}"
    error "Chart extraction produced no top-level directory"
  fi
  
  if [[ -f "${top_dir}/Chart.yaml" ]] && [[ -d "${top_dir}/templates" ]]; then
    chart_root="${top_dir}"
  elif [[ -d "${top_dir}/kube-prometheus-stack" ]] && [[ -f "${top_dir}/kube-prometheus-stack/Chart.yaml" ]]; then
    chart_root="${top_dir}/kube-prometheus-stack"
  else
    # Fallback: any dir under temp_dir that has Chart.yaml and templates/
    chart_root=""
    while IFS= read -r f; do
      local d
      d=$(dirname "${f}")
      if [[ -d "${d}/templates" ]]; then chart_root="${d}"; break; fi
    done < <(find "${temp_dir}" -name "Chart.yaml" -type f 2>/dev/null)
    if [[ -z "${chart_root}" ]]; then
      chart_root=$(find "${temp_dir}" -name "Chart.yaml" -type f 2>/dev/null | head -1 | xargs dirname)
    fi
  fi
  
  if [[ -z "${chart_root}" ]] || [[ ! -f "${chart_root}/Chart.yaml" ]]; then
    warn "Could not locate chart root (Chart.yaml + templates/) under ${temp_dir}"
    rm -rf "${temp_dir}" "${rendered_file}"
    return 1
  fi
  
  debug "Using chart root: ${chart_root}"
  
  # Render chart to get concrete image references
  if ! helm template prometheus-download "${chart_root}" --namespace prometheus > "${rendered_file}" 2>/dev/null; then
    warn "helm template failed for ${chart_root}. Check that helm is installed and chart is valid."
    rm -rf "${temp_dir}" "${rendered_file}"
    return 1
  fi
  
  # Parse "image:" lines from rendered YAML (key named "image", not imagePullPolicy etc.)
  # Match both "  image: repo:tag" and "  - image: repo:tag" (list item)
  local images=()
  while IFS= read -r line; do
    line=$(echo "${line}" | sed -E 's/^[[:space:]]*(-[[:space:]]+)?image:[[:space:]]*//' | tr -d '"' | tr -d "'" | sed 's/[[:space:]]*#.*//')
    line=$(echo "${line}" | xargs)
    if [[ -n "${line}" ]] && [[ "${line}" != "null" ]]; then
      # Basic sanity: looks like repo/image or registry/repo/image, optionally :tag or @sha256:...
      if [[ "${line}" =~ .+/.+ ]] || [[ "${line}" =~ .+:.+ ]] || [[ "${line}" =~ .+@sha256:[a-fA-F0-9]+ ]]; then
        images+=("${line}")
      fi
    fi
  done < <(grep -E '^\s+(-\s+)?image:\s+' "${rendered_file}" || true)
  
  # Fallback: prometheus-config-reloader uses "tag: \"\"" in values, resolved from appVersion.
  # kube-prometheus-stack main Chart.yaml has appVersion equal to operator version (e.g. v0.88.0).
  if [[ -f "${chart_root}/Chart.yaml" ]]; then
    local appver
    appver=$(grep -E '^appVersion:' "${chart_root}/Chart.yaml" 2>/dev/null | sed -E 's/^appVersion:[[:space:]]*["]?([^"]*)["]?/\1/' | xargs)
    if [[ -n "${appver}" ]]; then
      images+=("quay.io/prometheus-operator/prometheus-config-reloader:${appver}")
      debug "Added fallback image prometheus-config-reloader:${appver} from Chart.yaml appVersion"
    fi
  fi
  
  rm -rf "${temp_dir}" "${rendered_file}"
  
  # Deduplicate and output
  printf '%s\n' "${images[@]}" | sort -u | while IFS= read -r img; do
    [[ -n "${img}" ]] && echo "${img}"
  done
}

# Download Docker image and save as tar
# Note: Skip checking should be done in download_images() before calling this function
download_image() {
  local image="$1"
  local download_reason="${2:-missing}"  # Optional: "missing" or "mismatch"
  
  if [[ "${download_reason}" == "mismatch" ]]; then
    info "[DOWNLOAD] Re-downloading image (checksum mismatch, will overwrite): ${image}"
  else
    info "[DOWNLOAD] Downloading image (missing or first run): ${image}"
  fi
  
  local image_name
  image_name=$(echo "${image}" | sed 's|[\/:]|_|g')
  local image_file="${OUTPUT_DIR}/images/${image_name}.tar"
  
  # Pull image
  if ${CONTAINER_TOOL} pull "${image}" 2>&1 | tee -a "${DOWNLOAD_LOG_PATH}"; then
    info "Image pulled successfully"
  else
    error "Failed to pull image: ${image}"
  fi
  
  # Save image
  info "Saving image to: ${image_file}"
  if ${CONTAINER_TOOL} save "${image}" -o "${image_file}" 2>&1 | tee -a "${DOWNLOAD_LOG_PATH}"; then
    local image_size
    image_size=$(du -h "${image_file}" | cut -f1)
    info "Image saved: ${image_file} (${image_size})"
    
    # Verify file exists and has content
    if [[ ! -s "${image_file}" ]]; then
      error "Image file is empty: ${image_file}"
    fi
  else
    error "Failed to save image: ${image}"
  fi
}

# Download all images
download_images() {
  local chart_file="${OUTPUT_DIR}/charts/kube-prometheus-stack-${CHART_VERSION}.tgz"
  
  if [[ ! -f "${chart_file}" ]]; then
    error "Chart file not found: ${chart_file}"
  fi
  
  info "Extracting image list from chart..."
  local images
  readarray -t images < <(extract_images_from_chart "${chart_file}")
  
  if [[ ${#images[@]} -eq 0 ]]; then
    warn "No images found in chart. You may need to extract them manually."
    warn "Tip: ensure 'helm template <name> <chart_root>' runs successfully and chart_root has Chart.yaml and templates/."
    return 0
  fi
  
  info "Found ${#images[@]} image(s) to download"
  info "Using container tool: ${CONTAINER_TOOL}"
  
  # Create images list file
  local images_list="${OUTPUT_DIR}/images/images.list"
  > "${images_list}"
  
  # Download each image
  local downloaded_count=0
  local skipped_count=0
  for image in "${images[@]}"; do
    if [[ -n "${image}" ]]; then
      # Always add to images.list, regardless of whether we skip or download
      echo "${image}" >> "${images_list}"
      
      # Check if we should skip before calling download_image
      # Must not let set -e exit when should_skip_image returns 1/2; capture exit code explicitly
      local image_name
      image_name=$(echo "${image}" | sed 's|[\/:]|_|g')
      local image_file="${OUTPUT_DIR}/images/${image_name}.tar"
      
      local skip_result=0
      should_skip_image "${image_file}" || skip_result=$?
      if [[ ${skip_result} -eq 0 ]]; then
        skipped_count=$((skipped_count + 1))
        info "[RESUME] Skipping image (already present and verified): ${image}"
      elif [[ ${skip_result} -eq 2 ]]; then
        # Checksum mismatch: re-download
        download_image "${image}" "mismatch"
        downloaded_count=$((downloaded_count + 1))
      else
        # Missing or no checksum: download
        download_image "${image}" "missing"
        downloaded_count=$((downloaded_count + 1))
      fi
    fi
  done
  
  if [[ ${downloaded_count} -gt 0 ]]; then
    info "Downloaded ${downloaded_count} image(s)"
  fi
  if [[ ${skipped_count} -gt 0 ]]; then
    info "Skipped ${skipped_count} image(s) (already present and verified)"
  fi
  info "All images processed successfully"
  info "Image list saved to: ${images_list}"
}

# Create manifest files
create_manifests() {
  info "Creating manifest files..."
  
  # Version file
  echo "${CHART_VERSION}" > "${OUTPUT_DIR}/manifests/VERSION"
  
  # Create README
  cat > "${OUTPUT_DIR}/README.md" <<EOF
# Prometheus Offline Media Package

This directory contains all media required for offline installation of Prometheus.

## Contents

- **charts/**: Helm chart package
- **images/**: Docker images as tar files
- **manifests/**: Version and metadata files

## Chart Version

\`\`\`
${CHART_VERSION}
\`\`\`

## Images

\`\`\`
$(cat "${OUTPUT_DIR}/images/images.list" 2>/dev/null || echo "No images list found")
\`\`\`

## Usage

1. Transfer this directory to your offline environment
2. Load images: \`./scripts/load-images.sh --images-dir ./images\`
3. Install: \`./scripts/install.sh --offline --chart-dir ./charts/kube-prometheus-stack-${CHART_VERSION}.tgz\`

Generated by download.sh v${SCRIPT_VERSION}
EOF
  
  info "Manifest files created"
}

# Pack media into tar.gz
pack_media() {
  info "Packing media into tar.gz..."
  
  local pack_file="prometheus-offline-media-${CHART_VERSION}.tar.gz"
  local pack_path="${OUTPUT_DIR}/../${pack_file}"
  
  info "Creating package: ${pack_path}"
  
  # Ensure checksums manifest is up to date (if not already generated in main)
  # This is safe to call multiple times - it will regenerate the manifest
  update_checksums_manifest
  
  # Pack
  if tar -czf "${pack_path}" -C "$(dirname "${OUTPUT_DIR}")" "$(basename "${OUTPUT_DIR}")" 2>&1 | tee -a "${DOWNLOAD_LOG_PATH}"; then
    local pack_size
    pack_size=$(du -h "${pack_path}" | cut -f1)
    info "Package created successfully: ${pack_path} (${pack_size})"
    info "You can transfer this file to your offline environment"
  else
    error "Failed to create package"
  fi
}

# Verify downloaded media
verify_media() {
  info "Verifying downloaded media..."
  
  local chart_file="${OUTPUT_DIR}/charts/kube-prometheus-stack-${CHART_VERSION}.tgz"
  
  # Verify chart
  if [[ -f "${chart_file}" ]]; then
    if tar -tzf "${chart_file}" &>/dev/null; then
      info "Chart verification: OK"
    else
      error "Chart verification failed: ${chart_file}"
    fi
  else
    error "Chart file not found: ${chart_file}"
  fi
  
  # Verify images
  local image_count
  image_count=$(find "${OUTPUT_DIR}/images" -name "*.tar" -type f | wc -l)
  if [[ ${image_count} -gt 0 ]]; then
    info "Image verification: Found ${image_count} image file(s)"
  else
    warn "No image files found"
  fi
  
  # Determine which checksum tool to use (for both manifests and images)
  local verify_cmd=""
  if command -v sha256sum >/dev/null 2>&1; then
    verify_cmd="sha256sum -c"
  elif command -v shasum >/dev/null 2>&1; then
    verify_cmd="shasum -a 256 -c"
  fi
  
  # Verify global checksums manifest if exists
  local checksum_file="${OUTPUT_DIR}/manifests/checksums.txt"
  if [[ -f "${checksum_file}" ]] && [[ -n "${verify_cmd}" ]]; then
    info "Verifying checksums from manifest..."
    local checksum_relative="manifests/checksums.txt"
    local verify_output
    verify_output=$(cd "${OUTPUT_DIR}" && ${verify_cmd} "${checksum_relative}" 2>&1)
    local verify_exit=$?
    if [[ ${verify_exit} -eq 0 ]]; then
      info "Manifest checksums: OK"
    else
      error "Manifest checksum verification failed. Output:\n${verify_output}"
    fi
  else
    [[ ! -f "${checksum_file}" ]] && debug "No checksums manifest found"
    [[ -z "${verify_cmd}" ]] && warn "Neither sha256sum nor shasum found. Skipping checksum verification."
  fi
  
  # Verify images/checksums.txt if exists (standalone images dir verification)
  local images_checksum="${OUTPUT_DIR}/images/checksums.txt"
  if [[ -f "${images_checksum}" ]] && [[ -n "${verify_cmd}" ]]; then
    info "Verifying images directory checksums..."
    local img_verify_output
    img_verify_output=$(cd "${OUTPUT_DIR}/images" && ${verify_cmd} checksums.txt 2>&1)
    local img_verify_exit=$?
    if [[ ${img_verify_exit} -eq 0 ]]; then
      info "Images checksums: OK (current image set is valid)"
    else
      error "Images checksum verification failed. Output:\n${img_verify_output}"
    fi
  else
    [[ ! -f "${images_checksum}" ]] && debug "No images/checksums.txt found"
  fi
  
  info "Media verification completed successfully"
}

main() {
  parse_args "$@"
  
  init_log
  info "Prometheus Offline Media Download Script v${SCRIPT_VERSION}"
  
  # Record start time
  local start_time
  start_time=$(date +%s)
  
  check_prerequisites
  
  # Get chart version
  CHART_VERSION=$(get_chart_version)
  info "Chart version: ${CHART_VERSION}"
  
  # Validate version exists
  if ! validate_chart_version "${CHART_VERSION}"; then
    warn "Chart version ${CHART_VERSION} may not be available, but continuing..."
  fi
  
  # Create directory structure
  create_media_structure
  
  # Load existing checksums manifest if in resume mode
  if [[ "${RESUME}" == "true" ]]; then
    load_checksums_manifest
  fi
  
  # Download chart
  download_chart "${CHART_VERSION}"
  
  # Download images
  download_images
  
  # Create manifests
  create_manifests
  
  # Update checksums manifest after all downloads
  update_checksums_manifest
  
  # Verify
  verify_media
  
  # Pack if requested
  if [[ "${PACK_MEDIA}" == "true" ]]; then
    pack_media
  fi
  
  # Calculate elapsed time
  local end_time elapsed_time hours minutes seconds
  end_time=$(date +%s)
  elapsed_time=$((end_time - start_time))
  
  hours=$((elapsed_time / 3600))
  minutes=$(((elapsed_time % 3600) / 60))
  seconds=$((elapsed_time % 60))
  
  # Format time string
  local time_str=""
  if [[ ${hours} -gt 0 ]]; then
    time_str="${hours}h ${minutes}m ${seconds}s"
  elif [[ ${minutes} -gt 0 ]]; then
    time_str="${minutes}m ${seconds}s"
  else
    time_str="${seconds}s"
  fi
  
  info "Download completed successfully!"
  info "Total time: ${time_str}"
  info "Media location: ${OUTPUT_DIR}"
  if [[ "${PACK_MEDIA}" == "true" ]]; then
    info "Package location: $(dirname "${OUTPUT_DIR}")/prometheus-offline-media-${CHART_VERSION}.tar.gz"
  fi
  info "Next steps:"
  info " 1. Transfer media to offline environment"
  info " 2. Load images using: ./scripts/load-images.sh --images-dir ${OUTPUT_DIR}/images"
  info " 3. Install using: ./scripts/install.sh --offline --chart-dir ${OUTPUT_DIR}/charts/kube-prometheus-stack-${CHART_VERSION}.tgz"
}

main "$@"
