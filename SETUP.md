## RST - Repository-Specific Tokens

RST - access token Forgejo, ограниченный одним или несколькими репозиториями.
Используется CI/CD и сервисами вместо deploy keys.

### Управление: `forgejo-rst`

Команда доступна на всех agit-нодах в `/usr/local/sbin/forgejo-rst`.
Требует запуска от root (через ShellTo или локально).

```sh
forgejo-rst list                                           # список RST токенов
forgejo-rst audit                                          # diff CSV vs Forgejo
forgejo-rst sync                                           # создать недостающие из CSV
forgejo-rst sync --prune                                   # + удалить лишние
forgejo-rst create --repo <org/repo> --name <token-name>  # создать токен
forgejo-rst rotate --name <token-name>                     # ротировать токен
forgejo-rst rotate-all                                     # ротировать все
forgejo-rst delete --name <token-name>                     # удалить токен
forgejo-rst check --name <token-name>                      # проверить токен
forgejo-rst where --name <token-name>                      # найти в source tree

# для конкретного пользователя:
forgejo-rst --user <username> list
```

### Конфиг

`/usr/local/etc/forgejo/conf/rst.env` - деплоится через setup.feature-mgit (ранее setup.common-forgejo).

| Переменная | Назначение |
|---|---|
| `FORGEJO_URL` | Hostname ноды |
| `FORGEJO_API` | API endpoint (обычно 127.0.0.1:3000) |
| `FORGEJO_ADMIN_USER` | Бот-аккаунт с правами site-admin |
| `FORGEJO_USER` | Пользователь-владелец токенов |
| `DATA_PATH` | Путь к CSV-реестру |

### CSV-реестр токенов

Каждая нода хранит реестр RST-токенов в `DATA_PATH` (`/usr/local/etc/forgejo/data/`).
Формат строки: `token_name,repo_org,repo_name,token_scopes`.
`sync` приводит состояние Forgejo в соответствие с CSV; `audit` показывает расхождения.

---

# Google OAuth Client

- go to Google Cloud - Google Auth Platform - Clients: https://console.cloud.google.com/auth/clients

- create Oauth2.0 Client ID:
Type - Web Application
Name = `agitxx.stage.xyz`
Authorised redirect URIs = `https://agitxx.stage.xyz/user/oauth2/Google/callback`

- copy generated ClientID & Client Secret to Forgejo web insterface (Site Administration - Identity & Access - Authentication sources)
