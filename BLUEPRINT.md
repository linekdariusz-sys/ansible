# Ansible Podman Blueprint (DevOps)

## 1. Cel projektu

Projekt automatyzuje cykl zycia kontenerow Podman na wielu hostach:

- wdrazanie kontenerow (`deploy`),
- usuwanie kontenerow (`remove`),
- monitoring i raportowanie (`monitor`),
- opcjonalna publikacja uslug przez `httpd` jako reverse proxy TLS.

Mechanizm jest uniwersalny: obsluguje zarowno lekkie uslugi (np. Grafana), jak i workloady GPU z dodatkowymi uprawnieniami (`cap_add`, `shm_size`, `device`) zgodnie z definicja w `containers.yaml`.

## 2. Zakres funkcjonalny

### 2.1 Deploy

`playbooks/deploy_dispatch.yaml`:

- wybiera kontenery do uruchomienia (`container` pojedynczy albo cala lista `containers`),
- waliduje schemat danych (`playbooks/validate_containers_schema.yaml`),
- dla kazdego kontenera probuje nody sekwencyjnie (`tasks/deploy/container_on_nodes.yaml`),
- na nodzie wykonuje role:
  - `preflight`,
  - `registry`,
  - `container`,
  - `httpd` (tylko gdy `http_proxy: true`),
- buduje wynik zbiorczy `deploy_results` i failuje playbook, gdy cokolwiek sie nie wdrozy.

### 2.2 Remove

`playbooks/remove_dispatch.yaml`:

- wybiera kontenery do usuniecia (`container` albo `containers`),
- waliduje schemat (bez wymogu `image`),
- probuje usuniecia z kolejnych nodow (`tasks/remove/container_from_nodes.yaml` + `tasks/remove/container_from_single_node.yaml`),
- usuwa kontener i opcjonalna konfiguracje `httpd`,
- buduje `remove_results` i failuje playbook przy niepowodzeniach.

### 2.3 Monitor i self-healing

`playbooks/monitor.yaml`:

- waliduje schemat (bez wymogu `image`),
- na hostach monitoruje kontenery przypisane do danego noda (`monitor_single.yaml`),
- jesli kontener nie istnieje, probuje auto-deploy (self-healing),
- wykonuje healthcheck URL (jesli zdefiniowany),
- agreguje raporty i generuje `report.html` przez `roles/report/templates/report.html.j2`,
- failuje playbook, jesli wykryto status `failed` lub `unreachable`.

## 3. Struktura katalogow

```text
.
├── containers.yaml
├── examples/
│   └── containers/
│       ├── simple.yaml
│       ├── gpu.yaml
│       ├── monitoring_post_headers.yaml
│       └── full.yaml
├── group_vars/
│   └── all.yaml
├── host_vars/
│   └── example-host.yaml
├── inventory/
│   └── hosts.yaml
└── playbooks/
    ├── deploy_dispatch.yaml
    ├── remove_dispatch.yaml
    ├── monitor.yaml
    ├── monitor_single.yaml
    ├── validate_containers_schema.yaml
    ├── tasks/
    │   ├── deploy/
    │   │   ├── container_on_nodes.yaml
    │   │   └── container_on_single_node.yaml
    │   └── remove/
    │       ├── container_from_nodes.yaml
    │       └── container_from_single_node.yaml
    └── roles/
        ├── container/tasks/main.yaml
        ├── preflight/tasks/main.yaml
        ├── registry/tasks/main.yaml
        ├── httpd/
        │   ├── tasks/main.yaml
        │   └── templates/vhost.conf.j2
        └── report/templates/report.html.j2
```

## 4. Wymagania projektowe i runtime

### 4.1 Kontroler Ansible

- Ansible z mozliwoscia uruchamiania playbookow z `become: true`.
- Kolekcja `containers.podman` (wykorzystywana przez `podman_login`, `podman_container` i `podman_container_info`).
- Dostep SSH do hostow z inventory (lub local connection dla `localhost`).

### 4.2 Hosty docelowe

- `podman` zainstalowany.
- Dla `http_proxy: true`:
  - `httpd` + moduly `ssl`, `proxy`, `proxy_http`, `headers`,
  - certyfikat i klucz:
    - `/etc/pki/tls/certs/<hostname>.crt`
    - `/etc/pki/tls/private/<hostname>.key`
- Dla workloadow GPU:
  - dzialajace `nvidia-smi`,
  - poprawna ekspozycja GPU dla Podmana.

## 5. Role i odpowiedzialnosci

### 5.1 `preflight`

Weryfikuje:

- czy playbook dziala jako root (`become`),
- obecnosc `podman`,
- konflikty portow hosta,
- poprawna konfiguracje `healthcheck` (jesli zdefiniowany),
- prerekwizyty `httpd` i certyfikatow przy `http_proxy`,
- konflikty GPU (na podstawie aktualnie dzialajacych kontenerow).

### 5.2 `registry`

- logowanie do registry przez `containers.podman.podman_login` z danych `group_vars/all.yaml`.

### 5.3 `container`

- obsluga `deploy` i `remove`,
- tworzenie, uruchamianie i usuwanie kontenerow przez `containers.podman.podman_container`,
- opcjonalne argumenty GPU, volume, env, command i jawne opcje `podman_container`,
- healthcheck startowy po wdrozeniu,
- rollback na bledzie wdrozenia przez `state: absent`.

### 5.4 `httpd`

- generowanie vhost per kontener (`vhost.conf.j2`),
- backup poprzedniej konfiguracji,
- `apachectl configtest` przed reload,
- rollback konfiguracji przy bledzie,
- TLS hardening:
  - TLS >= 1.2,
  - cipher baseline,
  - HSTS i dodatkowe naglowki security.

### 5.5 `report`

- generowanie raportu HTML (`report.html`) z agregacja:
  - healthy/success,
  - failed,
  - unreachable.

## 6. Kontrakt danych `containers.yaml`

Minimalny kontrakt (walidowany):

- `containers` - lista obiektow.
- dla kazdego kontenera:
  - `name` (string, required),
  - `version` (string, required),
  - `nodes` (lista stringow, required),
  - `image` (required dla deploy),
  - opcjonalne: `ports`, `volumes`, `env`, `command`, `gpu_ids`, `device`, `cap_add`, `cap_drop`, `shm_size`, `privileged`, `security_opt`, `restart_policy`, `healthcheck`, `monitoring`, `startup_timeout`.

Walidacja jest celowo neutralna bez ograniczania przypadkow high-privilege i GPU.

## 7. Przeplyw wykonania

### 7.1 Deploy (high level)

1. Wylicz `containers_to_run`.
2. Waliduj schemat.
3. Dla kontenera:
   - probe nodow po kolei,
   - preflight -> registry -> container -> httpd.
4. Zapisz status per kontener.
5. Fail globalnie, jesli co najmniej jeden kontener nieudany.

### 7.2 Remove

1. Wylicz `containers_to_run`.
2. Waliduj schemat.
3. Dla kontenera:
   - probe nodow po kolei,
   - remove container (+ httpd jesli wlaczone).
4. Fail globalnie przy niepowodzeniach.

### 7.3 Monitor

1. Waliduj schemat.
2. Na hostach monitoruj kontenery przypisane do hosta.
3. Brak kontenera -> proba self-healing deploy.
4. Agregacja i raport HTML na `localhost`.
5. Fail globalnie przy `failed`/`unreachable`.

## 8. Operacyjne scenariusze uzycia

### 8.1 Deploy wszystkich kontenerow

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml -e @containers.yaml
```

### 8.2 Deploy pojedynczego kontenera (ad hoc)

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml \
  -e 'container={"name":"grafana","version":"v1","image":"grafana/grafana:latest","nodes":["localhost"]}'
```

### 8.3 Remove

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/remove_dispatch.yaml -e @containers.yaml
```

### 8.4 Monitor + raport

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/monitor.yaml -e @containers.yaml
```

## 9. Observability i artefakty

- `report.html` jest generowany lokalnie po monitoringu.
- `deploy_results`, `remove_results`, `all_reports` sa emitowane przez `debug`.
- per-kontener i per-node statusy sluza do szybkiej diagnostyki rolloutow.

## 10. Znane ryzyka i decyzje architektoniczne

- Sekrety w `group_vars/all.yaml` wymagaja produkcyjnie `ansible-vault`.
- Rola `container` uzywa `containers.podman.podman_container`; legacy `extra_args` jest ograniczone do znanych flag, a nowe opcje powinny byc jawnie mapowane na pola modulu.
- `ignore_errors` wystepuje w kilku miejscach przeplywu i moze maskowac niektore przyczyny, choc finalny status jest agregowany.
- Self-healing jest celowo prosty i opiera sie na "container exists + healthcheck URL".

## 11. Rozwoj i roadmap

Priorytety techniczne:

1. Vault + polityka sekretow.
2. Wzmocnienie idempotencji i redukcja `ignore_errors`.
3. Migracja deployu do natywnego modulu Podman.
4. Dodanie `README` + `collections/requirements.yml` + `ansible-lint`.
5. Dodanie testow Molecule dla ról krytycznych.
