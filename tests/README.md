# Tests

Basic local checks for this Ansible/Podman project.

## Syntax Checks

```bash
tests/run_syntax_checks.sh
```

This validates the main playbooks with `containers.yaml` and every example in
`examples/containers/`.

## Local Smoke Test

```bash
tests/smoke_local_simple.sh
```

This deploys `examples/containers/simple.yaml` on `localhost`, runs monitoring,
removes the container, and verifies that `nginx-simple-v1` is absent.

The smoke test:

- does not require GPU,
- uses the locally available `docker.io/library/nginx:alpine` image,
- disables registry login with `registry.enabled=false`,
- cleans up the test container on exit.
