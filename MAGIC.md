# MAGIC.md — setup.machine-mgit

## What the package is

- A whole machine role, in the shape `setup.machine-mdci` takes for a work server: it installs the service, not a bolt-on several hosts share.
- Its body came unchanged from an existing Forgejo package: two install fragments and three `data/os-commands` files, byte for byte, modes included. `SETUP.md`, the operator reference, travelled with it.
- The per-host half is not here. A host's `app.ini`, `rst.env` and token-registry CSVs belong to its own instance project, which supplies them through `data/forgejo-conf/` and `data/forgejo-data/`.

## Names and providers

- It provides `standard/setup.machine-mgit`, the form every machine package in this repository declares.
- It provides no `cloud.all/` alias. One name has one provider: another Forgejo package keeps `cloud.all/setup.feature-mgit`, and a second provider of that name would make one capability resolve to two projects.
- Keywords: `mgit`, `mgit-machine`, `forgejo`.

## MDCI_USER and MDCI_PKEY come from the instance

The heading is the stale wording: the pair comes from the deploy client, not the instance.

- `common-mgit.install.txt` stops with `ERROR: MDCI_USER not set!`, and then with `ERROR: MDCI_PKEY not set!`.
- Both values are defined once, in the namespace deploy client project, which also requires `standard/setup.feature-mdci-client`.
- No instance project carries an `MDCI_USER` or `MDCI_PKEY` spec of its own.
- So a host whose sequence supplies no deploy client stops at this fragment, and every step after it on that host is skipped.

## What the floor collects for it

- `data/os-commands/`: the FreeBSD floor collects that directory for every project with `**`, so `forgejo-rst`, `forgejo-rst-setup` and `forgejo-rst.sh` reach `/usr/local/mdci-files/os-commands`, and then `/usr/local/sbin`, with no declaration here.
- `data/forgejo-conf/` and `data/forgejo-data/`: declared here with `**` and filled by the instance. They are two landing directories the floor does not know, so the pair is declared rather than inherited.
- `www/forgejo-lts` is installed from the `latest` pkg branch, so this package defines `FREEBSD_PKG_LATEST=YES`, which the floor's `0.prepare` step reads. The body's own comment at `common-mgit.install.txt:20` records that pairing.

## Seed import

- `data/os-commands/forgejo-seed` runs from `common-mgit.restart.txt` after Forgejo starts.
- It reads `users.csv`, `teams.members.csv` and `users.sshkeys.csv` from `DATA_PATH` (from `rst.env`, normally `/usr/local/etc/forgejo/data`).
- It applies `is_admin`, the Google login id and the Google auth-source id; resolves a team by its API id; sets `includes_all_repositories`; adds team members; adds SSH keys.
- `MGIT_ORG` names the organization. The mgit001 instance supplies `dev`.
- The package installs `jq` for the team-id lookup.

## Where a tenant name does not appear

- No command, variable, file or marker in this package carries a tenant's or a host's name. The generic parts are `git`, `forgejo` and `mgit`. A host name appears only in an instance project's own deploy target.
- `SETUP.md` travelled with the body and keeps its example OAuth client name. It is an operator example, not a value this package deploys.

## Forge commands

- `mgit-repo-create.fn.sh <forge project> <org>/<name>...` and `mgit-repo-key.fn.sh <forge project> <title> <public key file> <org>/<name>...` run from any workspace that holds this package and the forge's instance project. Each sends its half under `data/os-commands/` over that project's ssh target, as `root`.
- `forgejo-seed` titles each account SSH key with the key's own comment. Forgejo refuses a second key under a used title, and the seed accepts that refusal as done.
