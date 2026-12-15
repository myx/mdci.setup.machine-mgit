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

- `data/forgejo-conf/` — `app.ini` and `rst.env`, deployed to `/usr/local/etc/forgejo/conf`.
- `data/forgejo-data/` — the RST token registry CSVs, deployed to `/usr/local/etc/forgejo/data`.

Both are collected from the host project by the `**` selector, so this package declares the pair and carries neither directory. `data/os-commands/` holds `forgejo-rst`, `forgejo-rst-setup` and `forgejo-rst.sh`; the FreeBSD floor collects that directory for every project, so no declaration is needed here.

## Inputs

Declared by the instance project, as `image-install:context-variable:<NAME>:<operation>:<value>`.

| Variable | Meaning |
|---|---|
| `MDCI_USER` | The account Forgejo is configured to run as, created on the host with its authorised key. The install fragment stops without it. |
| `MDCI_PKEY` | The public key installed for that account. `client.deploy-*` supplies it for a namespace that has one. |
| `FREEBSD_PKG_LATEST` | Defined here as `YES`, so `www/forgejo-lts` resolves from the `latest` pkg branch. |

## Commands

On the host, in `/usr/local/sbin`:

| command | does |
|---|---|
| `forgejo-rst` | lists, audits, syncs, creates, rotates and deletes RST tokens against the CSV registry, from `rst.env` |
| `forgejo-rst-setup` | checks a deployed host works: it generates an admin token, deletes it, and changes the bot account's password, from `rst.env` |
| `forgejo-rst.sh` | the implementation the two commands above call |
