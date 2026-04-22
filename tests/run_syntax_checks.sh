#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p .ansible/tmp

echo "==> Syntax check: main containers.yaml"
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml --syntax-check -e @containers.yaml
ansible-playbook -i inventory/hosts.yaml playbooks/remove_dispatch.yaml --syntax-check -e @containers.yaml
ansible-playbook -i inventory/hosts.yaml playbooks/monitor.yaml --syntax-check -e @containers.yaml

echo "==> Syntax check: example container definitions"
for example in examples/containers/*.yaml; do
  echo "--> $example"
  ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml --syntax-check -e @"$example"
done

echo "All syntax checks passed."
