> **Language / Idioma:** **English** | [Español](es/desarrollo.md)

# Development, Quality, and Packaging Guide

See also [CONTRIBUTING.md](../CONTRIBUTING.md) for workflow and Conventional Commits, and [ARCHITECTURE.md](../ARCHITECTURE.md) for system internals.

## Repository Structure

- `install.sh`, `uninstall.sh`: idempotent host entrypoints.
- `config/`: example configuration and reference systemd/nftables/XML files.
- `templates/`: `{{VAR}}` templates rendered by `scripts/lib/render.py`.
- `scripts/lib/`: shared host libraries (`common.sh`, `config.sh`, `state.py`, `render.py`).
- `scripts/`: host lifecycle, guest provisioning, backups, updater, `mausctl`, and packager.
- `tests/`: static security, unit, mocked E2E, and real KVM tests (details in [docs/pruebas.md](pruebas.md)).
- `.github/workflows/ci.yml`: automated GitHub Actions CI checks.

## Code Quality Tools and Security Rules

1. All changes must pass `bash -n`, `shellcheck -x -S warning`, `python3 -m py_compile`, `xmllint`, `nft -c -f`, `tests/test_static_security.py`, and `python3 -m unittest discover -s tests -v`.
2. Never add local dev paths, real LAN IPs, real tailnet domains, personal usernames, or credentials anywhere in code, tests, or documentation.
3. Restrict `MAUS_ROOT_PREFIX` usage strictly to isolated tests under `/tmp`.

## Clean Reproducible Release Packaging

```bash
./scripts/package-release.sh v2.0.1
```

Runs the static secret/PII audit, exports strictly Git-tracked files (`git archive`) with normalized timestamps, and outputs `dist/maus-homeserver-v2.0.1.zip` plus its `.sha256`.

## Optional History Squash Before Public Release

If making a private repository public and you wish to drop pre-v2.0.0 prototype commits that contained sample environment strings, create a clean orphan root branch on a verified checkout before pushing:

```bash
git checkout --orphan clean-main
git commit -m "Release v2.0.1: Maus Home Server"
git branch -M clean-main main
```
