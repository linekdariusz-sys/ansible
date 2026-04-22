# ansible_podman - etap1 deploy

Etap 1 projektu obejmuje tylko wdrazanie kontenerow Podman przez Ansible:

- deploy kontenerow na wielu nodach z fallbackiem,
- walidacje `containers.yaml`,
- preflight hosta przed wdrozeniem,
- logowanie do registry,
- uruchamianie kontenerow przez `containers.podman.podman_container`,
- opcjonalny reverse proxy przez `httpd` z TLS,
- przyklady definicji kontenerow i podstawowe testy.

Remove, monitoring runtime, self-healing i raport HTML sa poza zakresem tej galezi.

## Wymagania

- Ansible na maszynie sterujacej.
- Kolekcja `containers.podman`.
- Dostep do hostow z `inventory/hosts.yaml`.
- Na hostach docelowych: `podman`.
- Dla `http_proxy: true`: `httpd`, wymagane moduly Apache i certyfikaty TLS.

Instalacja kolekcji:

```bash
ansible-galaxy collection install containers.podman
```

## Struktura

- `containers.yaml` - glowna definicja kontenerow.
- `examples/containers/` - przyklady definicji dla etapu deploy.
- `inventory/hosts.yaml` - hosty docelowe i ich atrybuty.
- `host_vars/example-host.yaml` - przyklad hostowych ustawien TLS/httpd.
- `group_vars/all.yaml` - konfiguracja registry.
- `playbooks/deploy_dispatch.yaml` - glowny entrypoint deploy.
- `playbooks/tasks/deploy/` - techniczne taski deploy per kontener i per node.
- `playbooks/roles/` - role `preflight`, `registry`, `container`, `httpd`.
- `tests/` - podstawowe testy lokalne.

## Deploy

Deploy wszystkich kontenerow z `containers.yaml`:

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml -e @containers.yaml
```

Deploy pojedynczego pliku przykladowego:

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml -e @examples/containers/simple.yaml
```

Lokalny deploy testowy bez logowania do registry:

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml \
  -e @examples/containers/simple.yaml \
  -e '{"registry":{"enabled":false}}'
```

## Testy

Syntax-check dla playbooka deploy i przykladow:

```bash
tests/run_syntax_checks.sh
```

Smoke test lokalnego deploya bez GPU:

```bash
tests/smoke_local_deploy.sh
```

Smoke test uruchamia `nginx-simple-v1`, weryfikuje go przez `podman_container_info`
i sprzata kontener bez uzycia playbooka remove, bo remove nie nalezy do etapu 1.

## Kontrakt `containers.yaml`

Minimalna definicja:

```yaml
containers:
  - name: my-service
    version: v1
    image: docker.io/library/nginx:alpine
    nodes: [localhost]
```

Pola wymagane:

- `name` - nazwa logiczna kontenera.
- `version` - wersja dolaczana do nazwy runtime: `<name>-<version>`.
- `image` - obraz kontenera.
- `nodes` - lista hostow z inventory, na ktorych wolno wykonac deploy.

Najczesciej uzywane pola opcjonalne:

- `ports` - mapowania portow, np. `"18080:80"`.
- `volumes` - bind mounty, np. `"/data:/var/lib/app:z"`.
- `env` - zmienne srodowiskowe jako mapa.
- `command` - komenda kontenera jako lista.
- `recreate` - wymuszenie odtworzenia kontenera.
- `healthcheck` - startup healthcheck po deploy.
- `startup_timeout` - czas oczekiwania na startup healthcheck.
- `http_proxy` i `base_path` - wlaczenie i sciezka reverse proxy przez `httpd`.
- `gpu_ids` i `gpu_strict` - przypisanie GPU przez CDI `nvidia.com/gpu=...`.
- `cap_add`, `cap_drop`, `shm_size`, `device`, `security_opt`, `privileged`.
- `restart_policy`, `network`, `memory`, `cpus`, `userns`, `pid`, `ipc`.

`extra_args` istnieje tylko jako legacy compatibility dla:

- `--cap-add=...`
- `--shm-size=...`

Nowe opcje powinny byc jawnie mapowane na pola `containers.podman.podman_container`.

## Przyklady

- `examples/containers/simple.yaml` - prosty deploy HTTP.
- `examples/containers/gpu.yaml` - deploy workloadu GPU.
- `examples/containers/full.yaml` - rozbudowany przyklad z wieloma opcjami.

## TLS/httpd przez host_vars

Hostowe ustawienia `httpd` mozna podac w `host_vars/<host>.yaml`:

```yaml
httpd_server_name: app.example.com
httpd_ssl_cert_file: /etc/pki/tls/certs/app.example.com.crt
httpd_ssl_key_file: /etc/pki/tls/private/app.example.com.key
```

Jesli tych zmiennych nie ma, fallback to:

```text
server_name = ansible_host albo nazwa hosta z inventory
cert       = /etc/pki/tls/certs/<server_name>.crt
key        = /etc/pki/tls/private/<server_name>.key
```

## Bezpieczenstwo

`group_vars/all.yaml` zawiera przykladowe dane registry. W srodowisku
produkcyjnym przenies je do `ansible-vault` albo innego mechanizmu sekretow.
