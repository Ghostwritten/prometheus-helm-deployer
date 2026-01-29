# Contributing to Prometheus Helm Deployer

Thank you for your interest in contributing. This document covers how to report issues, propose changes, and follow code style.

## Reporting issues

- **Search first:** Check existing issues in this repository to avoid duplicates.
- **Environment:** Include OS, shell (bash version), and whether you use Kubernetes or OpenShift.
- **Steps:** Provide minimal steps to reproduce (commands and env vars).
- **Logs:** Attach relevant log snippets (e.g. `/tmp/prometheus_install-*.log`). Redact secrets and internal hostnames if needed.

## Pull requests

### Branch naming

- `fix/` for bug fixes (e.g. `fix/offline-chart-path`)
- `feat/` for new features (e.g. `feat/optional-node-exporter`)
- `docs/` for documentation only (e.g. `docs/faq-ocp`)

### Workflow

1. Fork the repo and create a branch from `main`.
2. Make your changes; keep commits focused and messages clear.
3. Run local checks (see [Code style and checks](#code-style-and-checks)).
4. Open a PR with a short description and, if applicable, link to an issue.
5. Address review feedback. Maintainers will merge when ready.

### Scope

- Scripts: `scripts/*.sh` (Bash, no Bashisms that break on common Linux/macOS).
- Docs: Markdown in `docs/` and root `README.md` / `CHANGELOG.md`.
- Do not commit `offline-media/`, generated `*.yaml`, or `.env` (use `.env.example` as a template).

## Code style and checks

### Shell (Bash)

- Use Bash 4+ features only when necessary; prefer POSIX-friendly constructs when possible.
- Quote variables: `"${VAR}"`, especially in conditionals and command args.
- Use `[[ ]]` for conditionals in scripts that explicitly require Bash.
- Prefer `local` for function-scoped variables.
- Run [ShellCheck](https://www.shellcheck.net/) on changed scripts and fix reported issues where reasonable:

  ```bash
  shellcheck scripts/install.sh scripts/upgrade.sh scripts/uninstall.sh scripts/download.sh scripts/load-images.sh
  ```

  If a warning is intentionally ignored, add a directive (e.g. `# shellcheck disable=SC2xxx`) with a short comment.

### Documentation

- Use clear headings and code blocks with language tags (`bash`, `yaml`, etc.).
- Keep examples using generic placeholders (e.g. `node1,node2,node3`, `standard`, `registry.example.com:5000`).
- For new options or env vars, update both [README](README.md) and [Quick Start](QUICKSTART.md) (and [README-CN](README-CN.md) / [QUICKSTART-CN](QUICKSTART-CN.md) if you add Chinese content).

## License

By contributing, you agree that your contributions will be licensed under the [MIT License](../LICENSE).
