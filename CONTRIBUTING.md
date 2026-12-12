> **Language / Idioma:** **English** | [Español](docs/es/CONTRIBUTING.md)

# Contributing Guide — Maus Home Server

Thank you for contributing to **Maus Home Server**! Before opening a pull request, please review these rules designed to protect host safety, reproducibility, and bilingual maintainability.

---

## 1. Non-Negotiable Security Rules

1. **Never install OpenMausBot on the host** or mount the host Podman/Docker socket or host directories into the VM.
2. **Never run `nft flush ruleset`**: all firewall rules must live exclusively inside `table inet maus_guard`.
3. **Zero secrets or personal data**: never commit passwords, private keys, API tokens, real LAN IPs, private tailnet domains (`*.ts.net`), or real admin usernames in code, tests, docs, or commit messages.
4. **Zero runtime state in Git**: operational state, caches, logs, SSH keys, and VM disks must live in system FHS paths (`/etc/maus-homeserver`, `/var/lib/...`, `/var/cache/...`, `/var/log/...`), honoring `MAUS_ROOT_PREFIX` in isolated tests.
5. **Preserve persistent data**: never reformat `data.qcow2` if it already holds a LUKS2 signature or `MAUS_DATA` filesystem label.
6. **No `eval` or unsafe `source`**: all configuration files must be parsed strictly through [scripts/lib/config.sh](scripts/lib/config.sh).

---

## 2. Workflow, Language Convention, and Conventional Commits

- **Code, comments, docstrings, CLI output, and tests**: written in **English**.
- **Documentation**: maintained in **English** at root (`README.md`, `ARCHITECTURE.md`, `docs/`) alongside a synchronized **Spanish** translation (`README.es.md`, `docs/es/`).
- Create a descriptive branch from `main` (`fix/...`, `feat/...`, `docs/...`, `chore/...`).
- Write clear **Conventional Commits**, e.g.:
  - `feat(backup): add remote sftp target validation`
  - `fix(guest): read VM_NAME dynamically instead of hardcoded maus`
  - `docs(adr): document firewall watchdog decision`
  - `chore(ci): enforce shellcheck and py_compile checks`
- Update [CHANGELOG.md](CHANGELOG.md) under `## [Unreleased]` for behavior, CLI, or configuration changes, and document major architectural decisions under [docs/adr/](docs/adr/README.md).

---

## 3. Code Quality and Required Validation

- **Bash**: `#!/usr/bin/env bash` + `set -euo pipefail`, strict quoting, argument/path/port validation, atomic file writes (`mktemp` + `chmod` + `mv`), clean under `bash -n` and `shellcheck -x -S warning`.
- **Python**: Python 3 with type hints where appropriate, clear docstrings, and syntax validation via `python3 -m py_compile`.
- **Markdown**: cross-reference instead of duplicating content; keep all relative links valid in both English and Spanish docs.

Before submitting a PR, run:

```bash
python3 -m py_compile scripts/lib/*.py scripts/release-select.py tests/*.py
bash tests/run_all.sh
./scripts/package-release.sh v0.0.0-test
```

Always state clearly which checks ran in mocked/KVM environments and which require real physical hardware.
