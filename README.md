### Hexlet tests and linter status:

[![Actions Status](https://github.com/autobol4ik/devops-engineer-from-scratch-project-318/actions/workflows/hexlet-check.yml/badge.svg)](https://github.com/autobol4ik/devops-engineer-from-scratch-project-318/actions)

# Мониторинг доски объявлений

Проект разворачивает приложение с доской объявлений, отдельный сервер
мониторинга и кластер Managed Service for PostgreSQL. Приложение, Nginx, Node
Exporter, Nginx Prometheus Exporter и Promtail работают на сервере `app`.
Prometheus, Grafana и Loki работают на сервере `monitoring`.

Исходники приложения, production `Dockerfile` и app-only CI находятся в ветке
[`project-4`](https://github.com/autobol4ik/project-devops-deploy/tree/project-4)
форка. Этот репозиторий содержит только Ansible-конфигурацию, monitoring assets
и инфраструктурный CI. Полный SHA приложения закреплён в `APP_SOURCE_REF`
файла `Makefile`.

## Адреса

| Сервис | Адрес | IP |
| --- | --- | --- |
| Приложение | <https://hexlet-3.duckdns.org> | публичный `111.88.243.75`, приватный `10.130.0.7` |
| Grafana | <https://hexlet-4.duckdns.org> | публичный `158.160.58.139`, приватный `10.130.0.25` |
| Prometheus | <https://hexlet-4.duckdns.org/prometheus/graph> | публичный `158.160.58.139`, приватный `10.130.0.25` |
| Правила алертинга | <https://hexlet-4.duckdns.org/alerting/list> | публичный `158.160.58.139`, приватный `10.130.0.25` |
| Канал уведомлений | Telegram | — |

Для входа в Grafana используется пользователь `vladimir`; пароль хранится в
Ansible Vault в переменной `vault_grafana_admin_password`.

Loki не публикуется в интернете. На сервере мониторинга он доступен по `http://127.0.0.1:3100`, а с сервера приложения — только по приватному адресу monitoring-сервера.

## Подготовка инфраструктуры

На локальной машине нужны Git, Make, Python 3, `pip`, Ansible Core 2.21,
ansible-lint 26.6 и `jq`. Для Ansible требуется доступ по SSH к обеим VM с
правами `sudo`.

Клонируйте инфраструктурный репозиторий:

```bash
git clone git@github.com:autobol4ik/devops-engineer-from-scratch-project-318.git
cd devops-engineer-from-scratch-project-318
```

Создайте SSH-ключ и установите его публичную часть на обе VM:

```bash
ssh-keygen -t ed25519
ssh-copy-id vladimir@APP_PUBLIC_IP
ssh-copy-id vladimir@MONITORING_PUBLIC_IP
```

Нужны две VM с Ubuntu 24.04 в одной приватной сети:

| Группа | Имя в inventory | Назначение |
| --- | --- | --- |
| `app` | `hexlet-3-vm` | Приложение, Nginx и агенты наблюдаемости |
| `monitoring` | `hexlet-4-monitoring` | Prometheus, Grafana и Loki |

App-VM переиспользуется из проекта 3. База `bulletins` размещается в отдельном
кластере Managed Service for PostgreSQL `hexlet-4-postgresql` с приватным
доступом. Приложение подключается к порту `6432` с `sslmode=verify-full` и
закреплённым корневым сертификатом Yandex Cloud.

Для monitoring-сервера достаточно 2 vCPU с гарантированной долей 20%, 2 ГБ
RAM и сетевого HDD на 20 ГБ. DNS-записи `hexlet-3.duckdns.org` и
`hexlet-4.duckdns.org` должны указывать на публичные IP соответствующих VM.

Правила сетевого доступа:

| Сервер | Порт | Источник |
| --- | ---: | --- |
| app | 22 | Интернет, с ограничением частоты UFW |
| app | 80, 443 | Интернет |
| app | 9090, 9100, 9113 | Приватный IP monitoring-сервера |
| PostgreSQL | 6432 | Security group app-сервера |
| monitoring | 22 | Интернет, с ограничением частоты UFW |
| monitoring | 80, 443 | Интернет |
| monitoring | 3100 | Приватный IP app-сервера |

Порты Grafana `3000`, Prometheus `9090` и Loki `3100` не открываются публично. Для загрузки изображений приложению также нужны приватный bucket Object Storage и сервисный аккаунт с доступом к нему.

## Inventory и Vault

Создайте рабочий inventory из примера и укажите публичные и приватные адреса обеих VM:

```bash
cp ansible/inventories/production.example.yml ansible/inventories/production.yml
```

Секреты хранятся в зашифрованном файле `ansible/group_vars/all/vault.yml`. Для нового окружения его можно создать из примера:

```bash
cp ansible/group_vars/all/vault.yml.example ansible/group_vars/all/vault.yml
ansible-vault encrypt ansible/group_vars/all/vault.yml
```

Vault содержит следующие переменные:

- `vault_database_url`, `vault_database_username`, `vault_database_password`;
- `vault_s3_bucket`, `vault_s3_region`, `vault_s3_endpoint`;
- `vault_s3_access_key`, `vault_s3_secret_key`, `vault_s3_cdn_url`;
- `vault_metrics_basic_auth_password`;
- `vault_grafana_admin_password`, опциональный `vault_grafana_https_proxy`;
- `vault_telegram_bot_token`, `vault_telegram_chat_id`.

Пароль Vault хранится локально в `.vault-password` и не добавляется в Git.
Запишите туда тот же пароль, который был задан при шифровании `vault.yml`, и
ограничьте доступ к файлу:

```bash
read -rsp 'Vault password: ' VAULT_PASSWORD && printf '\n'
printf '%s\n' "$VAULT_PASSWORD" > .vault-password
unset VAULT_PASSWORD
chmod 600 .vault-password
```

Изменить зашифрованные значения можно командой:

```bash
make vault-edit
```

## Развёртывание

Установите зависимости и проверьте проект:

```bash
make install
make lint
make test
```

Подготовьте обе VM и выполните полный deploy. `make deploy` использует
закреплённый `APP_SOURCE_REF`; образ с этим тегом заранее публикует app-only CI
ветки `project-4`:

```bash
make prepare
make deploy
make smoke
```

Отдельные playbook можно запустить командами:

```bash
make deploy-monitoring
make deploy-app
```

Основные playbook находятся в `ansible/playbooks/`:

- `site.yml` — полное развёртывание;
- `monitoring.yml` — Prometheus, Grafana, Loki и HTTPS-прокси;
- `app.yml` — приложение, exporters, Nginx и Promtail;
- `smoke.yml` — сквозная проверка сервисов, метрик, dashboards, alerting и логов.

При push в `main` GitHub Actions проверяет границу репозитория и Ansible,
подтверждает существование образа с точным `APP_SOURCE_REF`, затем разворачивает
обе VM с этим неизменяемым SHA. Для workflow нужны secrets:

- `ANSIBLE_VAULT_PASSWORD`;
- `DEPLOY_SSH_PRIVATE_KEY`, `DEPLOY_SSH_KNOWN_HOSTS`, `DEPLOY_USER`;
- `APP_DEPLOY_HOST`, `APP_PRIVATE_IP`;
- `MONITORING_DEPLOY_HOST`, `MONITORING_PRIVATE_IP`.

## Метрики

| Компонент | Метрики | Endpoint |
| --- | --- | --- |
| Приложение | `process_uptime_seconds`, `http_server_requests_seconds_count`, `http_server_requests_seconds_bucket`, JVM memory, GC и threads | `http://APP_PRIVATE_IP:9090/actuator/prometheus` |
| CPU | `node_cpu_seconds_total` | `http://APP_PRIVATE_IP:9100/metrics` |
| RAM | `node_memory_MemAvailable_bytes`, `node_memory_MemTotal_bytes` | `http://APP_PRIVATE_IP:9100/metrics` |
| Диски | `node_filesystem_avail_bytes`, `node_filesystem_size_bytes` | `http://APP_PRIVATE_IP:9100/metrics` |
| Сеть | `node_network_receive_bytes_total`, `node_network_transmit_bytes_total` | `http://APP_PRIVATE_IP:9100/metrics` |
| Процессы и сервисы | `node_procs_running`, `node_procs_blocked`, `node_systemd_unit_state` | `http://APP_PRIVATE_IP:9100/metrics` |
| Nginx | `nginx_connections_active`, `nginx_connections_reading`, `nginx_connections_writing`, `nginx_connections_waiting`, `nginx_http_requests_total` | `http://APP_PRIVATE_IP:9113/metrics` |

Endpoint приложения защищён приватным allowlist и Basic Auth. Проверка выполняется с monitoring-сервера:

```bash
read -rsp 'Metrics password: ' METRICS_PASSWORD
curl -u "prometheus:${METRICS_PASSWORD}" http://APP_PRIVATE_IP:9090/actuator/prometheus
curl -u "prometheus:${METRICS_PASSWORD}" http://APP_PRIVATE_IP:9090/actuator/health
curl http://APP_PRIVATE_IP:9100/metrics
curl http://APP_PRIVATE_IP:9113/metrics
```

Nginx `stub_status` доступен только локально на app-сервере:

```bash
curl http://127.0.0.1:8081/stub_status
```

В Prometheus должны быть в состоянии `UP` три target с job `application`,
`node` и `nginx`. Проверить их можно через HTTP API:

```bash
curl 'https://hexlet-4.duckdns.org/prometheus/api/v1/query?query=up'
```

## Dashboards и алертинг

Grafana автоматически загружает пять dashboards:

- [System resources](https://hexlet-4.duckdns.org/d/hexlet-4-system);
- [Application](https://hexlet-4.duckdns.org/d/hexlet-4-application);
- [Nginx and HTTP](https://hexlet-4.duckdns.org/d/hexlet-4-nginx-http);
- [Service status](https://hexlet-4.duckdns.org/d/hexlet-4-status);
- [Logs](https://hexlet-4.duckdns.org/d/hexlet-4-logs).

Скриншоты ключевых панелей:

- [System resources](assets/system-resources.png);
- [Application](assets/application.png);
- [Nginx and HTTP](assets/nginx-http.png);
- [Log rate](assets/logs.png);
- [активные уведомления с доставкой в Telegram](assets/alert-firing.png).

Исходники dashboards находятся в
`ansible/roles/grafana/files/dashboards/`. После изменения JSON выполните
`make dashboards-lint`, затем `make deploy-monitoring`. Grafana подхватит
обновлённые файлы provisioning не позднее чем через 30 секунд.

Provisioning создаёт правила для следующих событий:

| Событие | Условие | Выдержка | Service | Severity |
| --- | --- | --- | --- | --- |
| Приложение недоступно | `up{job="application"} < 1` | 2 минуты | `application` | `critical` |
| Ответы 5xx | Частота 5xx больше нуля | 2 минуты | `application` | `warning` |
| Высокая загрузка CPU | Больше 85% | 10 минут | `host` | `warning` |
| Высокая загрузка RAM | Больше 90% | 10 минут | `host` | `warning` |
| Заполнение диска | Больше 85% | 15 минут | `host` | `warning` |
| Потеря обязательных метрик | Меньше трёх доступных target | 3 минуты | `monitoring` | `critical` |

Уведомления отправляются в Telegram. Токен бота и chat ID загружаются из Ansible Vault. Для сквозной проверки в согласованное окно остановите контейнер приложения минимум на две минуты, дождитесь сообщения о срабатывании и снова запустите контейнер:

```bash
docker stop hexlet-3-app
```

После получения firing-уведомления восстановите приложение:

```bash
docker start hexlet-3-app
```

После восстановления должен прийти resolved-сигнал.

## Логи

Приложение пишет JSON в stdout Docker. Nginx пишет JSON access-лог и передаёт error-лог через Rsyslog в JSON-файл. Promtail работает как systemd-сервис, добавляет labels `job`, `env`, `app`, `host` и отправляет данные в Loki.

Примеры LogQL-запросов:

```logql
{job="application"} | json
{job="nginx-access"} | json | status=~"5.."
{job="nginx-access"} | json | request_time >= 1
{job="nginx-access"} | json | remote_user=~"(?i).*vladimir.*"
{job="nginx-error"} | json
```

Проверка Loki с monitoring-сервера:

```bash
curl http://127.0.0.1:3100/ready

MARKER="hexlet-check-$(date +%s)"
curl -fsS "https://hexlet-3.duckdns.org/?smoke=${MARKER}" >/dev/null
sleep 10
curl -fsSG \
  --data-urlencode "query={job=\"nginx-access\"} |= \"${MARKER}\"" \
  http://127.0.0.1:3100/loki/api/v1/query_range
```
