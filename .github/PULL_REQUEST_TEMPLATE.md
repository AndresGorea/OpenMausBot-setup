## Description

Briefly describe what this Pull Request changes and which backlog item (e.g., `MHS-XXX` in [BACKLOG.md](../BACKLOG.md)) or issue it addresses.

## Change Type

- [ ] Bug fix (`fix`)
- [ ] New feature (`feat`)
- [ ] Documentation / ADR (`docs`)
- [ ] Maintenance / tests / CI (`chore`, `test`, `ci`)

## Mandatory Checklist

- [ ] Zero secrets, passwords, tokens, private keys, real IPs, tailnet names, or personal usernames included.
- [ ] No `eval`, direct `source` on editable config files, or `nft flush ruleset` introduced.
- [ ] All Bash scripts pass `bash -n` and `shellcheck -x -S warning`.
- [ ] All Python files pass `python3 -m py_compile`.
- [ ] `python3 -m unittest discover -s tests -v` passes (and `bash tests/test_kvm_boot.sh` if VM boot/disk logic changed).
- [ ] Documentation (both English and `README.es.md` / `docs/es/` when applicable) and [CHANGELOG.md](../CHANGELOG.md) updated.

## Verification Scope

- **Automated / mocked checks run**:
- **Physical hardware checks (if applicable or still pending)**:
