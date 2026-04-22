#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p .ansible/tmp

EXAMPLE="examples/containers/simple.yaml"
NO_REGISTRY='{"registry":{"enabled":false}}'
CONTAINER_NAME="nginx-simple-v1"

cleanup() {
  ansible localhost -c local -b \
    -m containers.podman.podman_container \
    -a "name=$CONTAINER_NAME state=absent" >/dev/null || true
}

trap cleanup EXIT

echo "==> Deploy simple local container"
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml \
  -e @"$EXAMPLE" \
  -e "$NO_REGISTRY"

echo "==> Verify simple local container exists"
ansible localhost -c local -b \
  -m containers.podman.podman_container_info \
  -a "name=$CONTAINER_NAME" \
  | tee .ansible/tmp/smoke_local_deploy_verify.log

if grep -q '"Name": "nginx-simple-v1"' .ansible/tmp/smoke_local_deploy_verify.log; then
  echo "Smoke deploy test passed."
else
  echo "Smoke deploy test failed: $CONTAINER_NAME was not found." >&2
  exit 1
fi
