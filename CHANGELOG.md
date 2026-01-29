# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- (None yet.)

### Changed

- (None yet.)

### Fixed

- (None yet.)

---

## [0.2.0] – 2025-01-26

### Added

- Documentation and contribution: `docs/` (README-CN, QUICKSTART, QUICKSTART-CN), CONTRIBUTING, FAQ, CHANGELOG.
- Environment template: `.env.example` for required/optional variables.
- CI: GitHub Actions workflow for shellcheck and script smoke tests.

### Changed

- Environment variable examples in scripts and docs use generic placeholders (e.g. `node1,node2,node3`, `standard`, `registry.example.com:5000`).
- Root README is in English; Chinese readme moved to `docs/README-CN.md`.

---

## [0.1.0] – Initial scope

- Scripts: `install.sh`, `uninstall.sh`, `upgrade.sh`, `download.sh`, `load-images.sh`.
- Support for Kubernetes and OpenShift, online and offline install/upgrade.
- Private image registry support via `PROM_IMAGE_REGISTRY` (K8s and OCP).
- MIT License.

[Unreleased]: https://github.com/your-org/prometheus-helm-deployer/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/your-org/prometheus-helm-deployer/releases/tag/v0.2.0
[0.1.0]: https://github.com/your-org/prometheus-helm-deployer/releases/tag/v0.1.0
