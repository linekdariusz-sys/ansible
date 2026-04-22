# Tests

Basic local checks for this Ansible/Podman project.

## Syntax Checks

```bash
tests/run_syntax_checks.sh
```

This validates the deploy playbook with `containers.yaml` and every example in
`examples/containers/`.

## Local Deploy Smoke Test

```bash
tests/smoke_local_deploy.sh
```

This deploys `examples/containers/simple.yaml` on `localhost` and verifies that
`nginx-simple-v1` exists. Cleanup is handled directly with
`containers.podman.podman_container state=absent`, because etap1 intentionally
does not include a remove playbook.

The smoke test:

- does not require GPU,
- uses the locally available `docker.io/library/nginx:alpine` image,
- disables registry login with `registry.enabled=false`,
- cleans up the test container on exit.
