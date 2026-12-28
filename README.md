# setup.machine-mgit

The Forgejo git-host machine, on top of the FreeBSD floor. It installs Forgejo from the FreeBSD package set, gives the mdci account the `git` group, and places the configuration and token-registry directories the host project supplies.

This is a whole machine role for a git host, as `setup.machine-mdci` is for a work server. The per-host half stays with the host, in its own instance project.

Maintainer notes: `MAGIC.md`. Operator reference for the RST tooling and the OAuth client: `SETUP.md`.

## Requires

- `standard/setup.machine-freebsd` — the FreeBSD floor.
- `standard/setup.feature-myx.common` — `setup.feature-myx.common`, which installs `myx.common` once before any step here.

## What it installs and configures

| step | fragment | does |
|---|---|---|
| before | `host/install/common-mgit.install.txt` | checks `myx.common`, `MDCI_USER` and `MDCI_PKEY`, sets up the host's client and server, adds the mdci account and its key, installs `git` and `www/forgejo-lts`, and gives the mdci account the `git` group |
| after | `host/install/common-mgit.restart.txt` | enables `forgejo` at boot and restarts it |

`www/forgejo-lts` is installed from the `latest` pkg branch, so this package defines `FREEBSD_PKG_LATEST=YES` for the floor's `0.prepare` step. The body's own comment at `common-mgit.install.txt:20` records that pairing.

## What the host supplies

- The `MGIT_` variables that fill the common `app.ini` and `rst.env`: `MGIT_ORG`, `MGIT_DOMAIN`, `MGIT_HTTP_PORT` and `MGIT_SSH_LISTEN_PORT` are needed. `MGIT_APP_NAME` (`Mgit <org>`), `MGIT_SSH_DOMAIN` (the domain) and `MGIT_SSH_PORT` (the listen port) have defaults.
- `data/forgejo-conf/` — only where the role's `app.ini` or `rst.env` does not fit: a file of the same name replaces it whole. Both are deployed to `/usr/local/etc/forgejo/conf`.
- `data/forgejo-data/` — the RST token registry CSVs, deployed to `/usr/local/etc/forgejo/data`.

Both folders are collected by the `**` selector, from this package and then the host project. `data/os-commands/` holds `forgejo-rst`, `forgejo-rst-setup` and `forgejo-rst.sh`; the FreeBSD floor collects that directory for every project, so no declaration is needed here.

## Inputs

Declared by the instance project, as `image-install:context-variable:<NAME>:<operation>:<value>`.

| Variable | Meaning |
|---|---|
| `MDCI_USER` | The account Forgejo is configured to run as, created on the host with its authorised key. The install fragment stops without it. |
| `MDCI_PKEY` | The public key installed for that account. `client.deploy-*` supplies it for a namespace that has one. |
| `FREEBSD_PKG_LATEST` | Defined here as `YES`, so `www/forgejo-lts` resolves from the `latest` pkg branch. |

## Google sign-in

Users sign in with Google. The restart fragment creates the Forgejo authentication source `Google` once, and updates it on every deploy, through `forgejo admin auth`. With either setting missing the fragment reports one warning and leaves the source as the forge holds it: it adds none and updates none, so a sign-in that works keeps working. Everything else installs.

| variable | where it is set |
|---|---|
| `MGIT_OAUTH_CLIENT_ID` | the instance project, as a `define:` line; the value `TBD` counts as missing |
| `MGIT_OAUTH_CLIENT_SECRET` | the instance project, as a `define:` line; the value `TBD` counts as missing |

In Google Cloud, create an OAuth client of type Web application with the authorised redirect URI `https://<host>/user/oauth2/Google/callback`. The restart fragment sets two keys of `[oauth2_client]` in the live `app.ini` on every deploy: `ACCOUNT_LINKING = auto` and `ENABLE_AUTO_REGISTRATION = false`. With both client settings given it restarts Forgejo once more at its end, so the running forge takes the changed source. So a Google sign-in is linked, with no further step, to the forge user that holds its mail address, and an address no forge user holds gets no account. A user signs in with the address the forge holds for it.

Forgejo's INTERNAL_TOKEN is `TBD` in the instance `app.ini`, and the restart fragment replaces it with a generated secret on every deploy, because the sync restores `TBD`. The conf folder is given to `git` so Forgejo can save its other generated secrets.

## Account seeding

Every account the deploy installs on the host is a forge user. The restart fragment runs `/usr/local/sbin/forgejo-accounts`, which writes `users.csv`, `users.sshkeys.csv` and `teams.members.csv` into `/usr/local/etc/forgejo/accounts` from `USER_LIST`: each name with the full name and the authorised keys of its host account. A `wheel` member and `MDCI_USER` are forge admins. Every account is a member of the group `maintainers`, admin or not. The group `contributors` is kept for users an instance list names. An instance sets the mail address and the Google id of a host account in `USER_EMAIL_LIST` and `USER_GOOGLE_LIST`, as `<name>=<value>` words. Where none is set the list leaves it empty, and the seed keeps the mail and the sign-in the forge user already holds. The seed makes up no address: for a row with none, and no such user on the forge, it warns and makes no user.

The restart fragment then runs `/usr/local/sbin/forgejo-seed`. It reads those account lists, and the instance's own `users.csv`, `teams.members.csv`, `users.sshkeys.csv` and `users.aliases.csv` from the deployed data directory. It creates or updates users, and applies `is_admin` and the Google login id. It keeps two default groups in each organization the instance names: `maintainers` administer every repository, and `contributors` read and take part through pull requests. A group a list names beside those two is made with write access to every repository. It then adds the members of both lists and installs SSH keys.

Where the instance's data directory holds `users.csv.generated`, that generated list is the whole set of forge users, and the host account lists are left out. It is built from account projects for an instance that declares `image-prepare:forge-seed-csvs`, as `MAGIC.md` describes.

`MGIT_ORG_LIST` names the organizations of the forge, filled with `image-install:context-variable:MGIT_ORG_LIST:ensure:<org>` by the instance, or by any project it requires. `MGIT_ORG` names one, and is read as a list of one. The seed makes each of them with its groups, and makes none where neither is set.

## Commands

On the host, in `/usr/local/sbin`:

| command | does |
|---|---|
| `forgejo-accounts` | writes the forge user, key and group lists from the accounts the deploy installed, for `forgejo-seed` |
| `forgejo-ini-set` | sets one key of one section of the forge config, and leaves a file that already holds the value unwritten |
| `mgit-repo-create` | creates private repositories, `<org>/<name>`, and leaves an existing one as it is |
| `mgit-repo-delete` | deletes repositories for good, `--delete <org>/<name>...`; without `--delete` as its first word it prints the syntax and changes nothing, and a repository that is not there is no failure |
| `mgit-repo-key` | registers a public key as a read-write deploy key on repositories, `<org>/*` for a whole organization; a key held read-only is replaced, a key held read-write is left as it is |
| `forgejo-rst` | lists, audits, syncs, creates, rotates and deletes RST tokens against the CSV registry, from `rst.env` |
| `forgejo-rst-setup` | checks a deployed host works: it generates an admin token, deletes it, and changes the bot account's password, from `rst.env` |
| `forgejo-rst.sh` | the implementation the two commands above call |
