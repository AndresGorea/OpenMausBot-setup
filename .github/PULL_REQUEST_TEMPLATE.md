## Descripción

Describe de forma concisa qué cambia este Pull Request y qué problema o tarea (por ejemplo, `MHS-XXX` de `BACKLOG.md`) resuelve.

## Tipo de cambio

- [ ] Corrección de error (`fix`)
- [ ] Nueva funcionalidad (`feat`)
- [ ] Documentación / ADR (`docs`)
- [ ] Mantenimiento / pruebas / CI (`chore`, `test`, `ci`)

## Lista de comprobación obligatoria

- [ ] No se han incluido secretos, contraseñas, tokens, claves privadas, IPs reales ni nombres personales.
- [ ] No se ha añadido `eval`, `source` sobre archivos editables ni `nft flush ruleset`.
- [ ] Todos los scripts Bash superan `bash -n` y `shellcheck -x -S warning`.
- [ ] Todos los módulos Python pasan `python3 -m py_compile`.
- [ ] Se ha ejecutado `python3 -m unittest discover -s tests -v` (y `bash tests/test_kvm_boot.sh` si afecta arranque/discos).
- [ ] Se ha actualizado la documentación pertinente y [CHANGELOG.md](../CHANGELOG.md) si aplica.

## Pruebas realizadas y alcance

- **Pruebas automatizadas ejecutadas**:
- **Validaciones en servidor físico (si aplica o pendientes)**:
