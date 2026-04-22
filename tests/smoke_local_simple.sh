#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p .ansible/tmp

EXAMPLE="examples/containers/simple.yaml"
NO_REGISTRY='{"registry":{"enabled":false}}'

cleanup() {
  ansible-playbook -i inventory/hosts.yaml playbooks/remove_dispatch.yaml \
    -e @"$EXAMPLE" \
    -e "$NO_REGISTRY" >/dev/null || true
}

trap cleanup EXIT

echo "==> Deploy simple local container"
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml \
  -e @"$EXAMPLE" \
  -e "$NO_REGISTRY"

echo "==> Monitor simple local container"
ansible-playbook -i inventory/hosts.yaml playbooks/monitor.yaml \
  -e @"$EXAMPLE" \
  -e "$NO_REGISTRY"

echo "==> Remove simple local container"
ansible-playbook -i inventory/hosts.yaml playbooks/remove_dispatch.yaml \
  -e @"$EXAMPLE" \
  -e "$NO_REGISTRY"

trap - EXIT

echo "==> Verify simple local container is absent"
ansible localhost -c local \
  -m containers.podman.podman_container_info \
  -a 'name=nginx-simple-v1' \
  | tee .ansible/tmp/smoke_local_simple_verify.log

if grep -q '"containers": \[\]' .ansible/tmp/smoke_local_simple_verify.log; then
  echo "Smoke test passed."
else
  echo "Smoke test failed: nginx-simple-v1 still appears to exist." >&2
  exit 1
fi
