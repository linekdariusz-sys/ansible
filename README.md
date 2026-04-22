# ansible_podman

Projekt do zarzadzania kontenerami Podman przez Ansible:

- deploy na wielu nodach z fallbackiem,
- remove z podsumowaniem wynikow,
- monitoring + self-healing + raport HTML,
- opcjonalny reverse proxy przez `httpd` z TLS.

## Szybki start

## 1) Wymagania

- Ansible na maszynie sterujacej.
- Kolekcja `containers.podman`.
- Dostep do hostow z `inventory/hosts.yaml`.
- Na hostach: `podman`, opcjonalnie `httpd` i certyfikaty TLS.

Przykladowa instalacja kolekcji:

```bash
ansible-galaxy collection install containers.podman
```

## 2) Gdzie co jest

- Definicje kontenerow: `containers.yaml`
- Inventory hostow: `inventory/hosts.yaml`
- Sekrety/logowanie do registry: `group_vars/all.yaml`
- Playbooki:
  - `playbooks/deploy_dispatch.yaml`
  - `playbooks/remove_dispatch.yaml`
  - `playbooks/monitor.yaml`

## 3) Podstawowe komendy

Deploy:

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml -e @containers.yaml
```

Remove:

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/remove_dispatch.yaml -e @containers.yaml
```

Monitor + raport:

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/monitor.yaml -e @containers.yaml
```

Syntax check:

```bash
ansible-playbook -i inventory/hosts.yaml playbooks/deploy_dispatch.yaml --syntax-check -e @containers.yaml
```

Podstawowe testy:

```bash
tests/run_syntax_checks.sh
tests/smoke_local_simple.sh
```

`run_syntax_checks.sh` sprawdza glowne playbooki i przyklady z `examples/containers/`.
`smoke_local_simple.sh` uruchamia lokalny deploy/monitor/remove prostego kontenera bez GPU i sprzata po sobie.

---

## Architektura w skrocie

### Deploy

1. Walidacja `containers.yaml` (`validate_containers_schema.yaml`).
2. Dla kazdego kontenera: proba deployu na kolejnych hostach z listy `nodes`.
3. Na nodzie: `preflight` -> `registry` -> `container` -> opcjonalnie `httpd`.
4. Zbiorcze `deploy_results` i fail przy bledach.

### Remove

1. Walidacja danych.
2. Proba usuniecia z kolejnych hostow.
3. Usuniecie kontenera i opcjonalnie configu `httpd`.
4. `remove_results` i fail przy bledach.

### Monitor

1. Walidacja danych.
2. Sprawdzenie reachability hosta i stanu kontenera.
3. Jesli kontener nie istnieje -> auto-deploy (self-healing).
4. Healthcheck URL.
5. Agregacja `all_reports` i generacja `report.html`.

---

## Parametryzacja `containers.yaml` (najwazniejsze)

To jest glowny plik sterujacy zachowaniem projektu.

## Struktura ogolna

```yaml
containers:
  - name: my-service
    version: v1
    image: my-registry/my-image:latest
    nodes: [localhost]
```

### Pola wymagane

- `name` - nazwa logiczna kontenera.
- `version` - wersja dolaczana do nazwy runtime (`<name>-<version>`).
- `nodes` - lista hostow z inventory, na ktorych wolno uruchomic kontener.
- `image` - wymagane przy deploy.

### Pola opcjonalne (najczesciej uzywane)

- `ports` - mapowania `HOST:CONTAINER`, np. `"9300:3000"`.
- `volumes` - mounty Podmana, np. `"/data:/var/lib/app:z"`.
- `env` - zmienne srodowiskowe (mapa klucz-wartosc).
- `command` - komenda nadpisujaca ENTRYPOINT/CMD (lista stringow).
- `cap_add` / `cap_drop` - capabilities kontenera, np. `SYS_ADMIN`.
- `shm_size` - rozmiar `/dev/shm`, np. `4g`.
- `device` - dodatkowe urzadzenia przekazywane do kontenera.
- `privileged`, `security_opt`, `restart_policy`, `memory`, `cpus`, `userns`, `pid`, `ipc` - natywne opcje `containers.podman.podman_container`.
- `extra_args` - legacy escape hatch; obslugiwane sa tylko `--cap-add=...` i `--shm-size=...`. Preferuj jawne pola powyzej.
- `recreate` - jesli `true`, kontener jest usuwany i tworzony ponownie.
- `http_proxy` - jesli `true`, tworzony jest vhost `httpd`.
- `base_path` - sciezka reverse proxy, np. `/grafana` albo `/`.
- `healthcheck` - startup healthcheck wykonywany po deploy.
- `monitoring` - healthcheck runtime wykonywany przez playbook monitorujacy.
- `monitoring.method` - metoda HTTP dla monitoringu (`GET` lub `POST`, domyslnie `GET`).
- `monitoring.headers` - naglowki HTTP dla monitoringu (np. `api_key`).
- `monitoring.body` - payload dla zapytan `POST`.
- `monitoring.body_format` - format body (domyslnie `json`).
- `monitoring.expected_status` - oczekiwany status HTTP (domyslnie `200`).
- `monitoring.timeout` - timeout zapytania monitorujacego w sekundach.
- `gpu_ids` - lista GPU, np. `[0,1]`.
- `gpu_strict` - gdy `true`, brak GPU powoduje fail deployu.
- `startup_timeout` - czas oczekiwania na startup healthcheck.

## Przyklad 1: lekki kontener (Grafana) z proxy

```yaml
containers:
  - name: grafana                        # Nazwa logiczna serwisu
    version: v1                          # Wersja runtime; finalnie: grafana-v1
    image: grafana/grafana:latest        # Obraz kontenera
    nodes: [localhost, server]           # Kolejnosc fallbacku nodow

    ports:
      - "9300:3000"                      # HOST:CONTAINER (host expose 9300)

    env:
      GF_SECURITY_ADMIN_PASSWORD: admin  # Sekret -> produkcyjnie do Vault

    volumes:
      - "/home/darek/grafana:/var/lib/grafana:z"  # Persistencja danych

    http_proxy: true                     # Wlaczenie vhosta httpd
    base_path: "/"                       # Publikacja pod root URL
    recreate: true                       # Wymusza restart przy deploy

    healthcheck:
      port: 9300                         # Sprawdzane lokalnie po deploy
      path: /api/health

    startup_timeout: 100                 # Czas na uzyskanie HTTP 200

    monitoring:
      url: "http://localhost:9300/api/health"  # Runtime monitoring URL
```

## Przyklad 2: workload GPU (bez ograniczania uprawnien)

```yaml
containers:
  - name: llm-big
    version: v1
    image: nexus.local/vllm:latest
    nodes: [gpu-prod-1, localhost]       # Preferowany host GPU + fallback

    gpu_ids: [0, 1, 2]                   # Konkretne GPU do przypisania
    gpu_strict: true                     # Fail, jesli GPU niedostepne

    ports:
      - "9502:8000"

    base_path: "/llm-big"

    shm_size: 4g                         # Przyklad dla modeli wymagajacych RAM shared
    cap_add:
      - SYS_ADMIN                        # Dozwolone gdy workload tego wymaga

    command:
      - "python"
      - "serve.py"
      - "--model"
      - "llama"

    healthcheck:
      port: 9502
      path: /health

    monitoring:
      url: "http://localhost:9502/api/health"
```

## Przyklad 3: monitoring POST (LLM probe z naglowkami i JSON)

```yaml
containers:
  - name: llm-chat
    version: v1
    image: nexus.local/llm-chat:latest
    nodes: [gpu-prod-1]
    ports:
      - "9600:8000"

    monitoring:
      url: "http://localhost:9600/v1/chat/completions" # Endpoint monitorowany
      method: "POST"                                   # Monitoring obsluguje GET i POST
      expected_status: 200                             # Oczekiwany kod odpowiedzi
      timeout: 10                                      # Timeout requestu
      headers:
        api_key: "replace-with-real-key"               # Przykladowy custom header
        Content-Type: "application/json"
      body_format: "json"                              # Payload jako JSON
      body:
        model: "llama-3.1"
        messages:
          - role: "user"
            content: "ping"
        max_tokens: 8
        temperature: 0
```

## Walidacja schematu - co sprawdzamy automatycznie

Playbooki uruchamiaja `playbooks/validate_containers_schema.yaml` i sprawdzaja:

- czy `containers` to niepusta lista,
- wymagane pola (`name`, `version`, `nodes`, a w deploy dodatkowo `image`),
- typy pol opcjonalnych,
- format portow (`NNNN:NNNN`).

To walidacja strukturalna: nie ogranicza workloadow GPU ani specjalnych capability.

## Przyklady definicji

Gotowe warianty startowe sa w `examples/containers/`:

- `simple.yaml` - prosty kontener HTTP.
- `gpu.yaml` - kontener GPU z `gpu_ids`, `shm_size` i `cap_add`.
- `monitoring_post_headers.yaml` - monitoring `POST` z naglowkami i JSON body.
- `full.yaml` - rozbudowany przyklad z wiekszoscia wspieranych opcji `podman_container`.

Przyklad hostowych ustawien TLS dla `httpd` jest w `host_vars/example-host.yaml`.

---

## inventory/hosts.yaml - jak mapowac hosty

Przykladowy host musi miec nazwe zgodna z wpisami w `nodes`:

```yaml
all:
  hosts:
    gpu-prod-1:
      ansible_host: gpu-prod-1
      gpus:
        - { id: 0 }
        - { id: 1 }
```

---

## Bezpieczenstwo i dobre praktyki

- Trzymaj sekrety (`registry.password`, hasla aplikacyjne) poza plaintextem:
  - `ansible-vault`,
  - zmienne srodowiskowe CI/CD.
- Testuj deploy najpierw na pojedynczym kontenerze.
- Uzywaj `--check` i `--syntax-check` przy zmianach playbookow.
- Przy `http_proxy: true` upewnij sie, ze certyfikaty sa obecne na hoście.

---

## Onboarding nowej osoby (checklista)

1. Przeczytaj `containers.yaml` i `inventory/hosts.yaml`.
2. Sprawdz dostep SSH/become do hostow.
3. Ustaw sekrety registry w `group_vars/all.yaml` lub Vault.
4. Uruchom `--syntax-check`.
5. Zrob deploy jednego kontenera testowego.
6. Uruchom monitoring i otworz wygenerowany `report.html`.
