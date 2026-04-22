# Ansible Podman Blueprint - etap1 deploy

## Cel

Ta galaz opisuje etap 1 projektu: wdrazanie kontenerow Podman przez Ansible.

Zakres:

- walidacja definicji kontenerow,
- deploy wielu kontenerow,
- fallback po nodach z `container.nodes`,
- preflight hosta docelowego,
- logowanie do registry,
- uruchamianie kontenerow przez `containers.podman.podman_container`,
- opcjonalna konfiguracja `httpd` jako reverse proxy TLS.

Poza zakresem etapu 1:

- remove playbook,
- monitoring runtime,
- self-healing,
- raport HTML.

## Przeplyw deploy

`playbooks/deploy_dispatch.yaml`:

1. Buduje liste kontenerow do wdrozenia.
2. Waliduje schemat przez `playbooks/validate_containers_schema.yaml`.
3. Dla kazdego kontenera wlacza `tasks/deploy/container_on_nodes.yaml`.
4. Dla kazdego noda wlacza `tasks/deploy/container_on_single_node.yaml`.
5. Na nodzie wykonuje role:
   - `preflight`,
   - `registry`,
   - `container`,
   - `httpd` gdy `http_proxy: true`.
6. Agreguje `deploy_results`.
7. Failuje globalnie, jesli dowolny kontener nie zostal wdrozony.

## Struktura

```text
.
├── ansible.cfg
├── containers.yaml
├── examples/
│   └── containers/
│       ├── simple.yaml
│       ├── gpu.yaml
│       └── full.yaml
├── group_vars/
│   └── all.yaml
├── host_vars/
│   └── example-host.yaml
├── inventory/
│   └── hosts.yaml
├── playbooks/
│   ├── deploy_dispatch.yaml
│   ├── validate_containers_schema.yaml
│   ├── tasks/
│   │   └── deploy/
│   │       ├── container_on_nodes.yaml
│   │       └── container_on_single_node.yaml
│   └── roles/
│       ├── container/tasks/main.yaml
│       ├── httpd/
│       │   ├── tasks/main.yaml
│       │   └── templates/vhost.conf.j2
│       ├── preflight/tasks/main.yaml
│       └── registry/tasks/main.yaml
└── tests/
    ├── README.md
    ├── run_syntax_checks.sh
    └── smoke_local_deploy.sh
```

## Role

### preflight

Sprawdza:

- czy playbook dziala z `become`,
- czy `podman` jest dostepny,
- konflikty portow,
- konfiguracje startup healthcheck,
- prerekwizyty `httpd`,
- certyfikaty TLS zgodnie z `host_vars`,
- konflikty GPU na podstawie `podman_container_info`.

### registry

Loguje do registry przez `containers.podman.podman_login`.

Login mozna wylaczyc dla testow:

```yaml
registry:
  enabled: false
```

### container

Wykonuje deploy przez `containers.podman.podman_container` z `state: started`.

Wspiera jawne pola modulu, m.in.:

- `ports`,
- `volumes`,
- `env`,
- `command`,
- `device`,
- `cap_add`,
- `cap_drop`,
- `shm_size`,
- `security_opt`,
- `privileged`,
- `restart_policy`,
- `network`,
- `memory`,
- `cpus`,
- `userns`,
- `pid`,
- `ipc`.

`extra_args` jest tylko legacy compatibility dla `--cap-add` i `--shm-size`.

### httpd

Dla `http_proxy: true`:

- generuje vhost,
- robi backup istniejacej konfiguracji,
- wykonuje `apachectl configtest`,
- reloaduje `httpd`,
- robi rollback konfiguracji przy bledzie.

## Testy

```bash
tests/run_syntax_checks.sh
tests/smoke_local_deploy.sh
```

Smoke test nie wymaga GPU. Uruchamia prosty kontener lokalny i sprzata go
bezposrednio modulem `containers.podman.podman_container state=absent`, poniewaz
remove playbook nie nalezy do etapu 1.
