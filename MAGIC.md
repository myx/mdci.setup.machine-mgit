# MAGIC.md — setup.machine-mgit

## What the package is

- A whole machine role, in the shape `setup.machine-mdci` takes for a work server: it installs the service, not a bolt-on several hosts share.
- Its body came unchanged from an existing Forgejo package: two install fragments and three `data/os-commands` files, byte for byte, modes included. `SETUP.md`, the operator reference, travelled with it.
- `app.ini` and `rst.env` are the role's, in `data/forgejo-conf/`, with `@MGIT_*@` placeholders. An instance declares the `MGIT_` variables. A file it ships under the same name replaces the role's whole.
- The token-registry CSVs belong to the instance project, in `data/forgejo-data/`.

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
- It reads `users.csv`, `teams.members.csv`, `users.sshkeys.csv` and `users.aliases.csv` from `DATA_PATH` (from `rst.env`, normally `/usr/local/etc/forgejo/data`).
- It applies `is_admin`, the Google login id and the Google auth-source id; resolves a team by its API id; sets `includes_all_repositories`; adds team members; adds SSH keys.
- `MGIT_ORG_LIST` names the organizations, filled with `ensure`; `MGIT_ORG` is read as a list of one. With neither set the seed makes no organization.
- A group row named `<org>/<group>` is that organization's alone. A bare name is every organization's.
- The package installs `jq` for the team-id lookup.

## Where a tenant name does not appear

- No command, variable, file or marker in this package carries a tenant's or a host's name. The generic parts are `git`, `forgejo` and `mgit`. A host name appears only in an instance project's own deploy target.
- `SETUP.md` travelled with the body and keeps its example OAuth client name. It is an operator example, not a value this package deploys.

## Forge commands

- `mgit-repo-create.fn.sh <forge project> <org>/<name>...` and `mgit-repo-key.fn.sh <forge project> <title> <public key file> <org>/<name>...` run from any workspace that holds this package and the forge's instance project. Each sends its half under `data/os-commands/` over that project's ssh target, as `root`.
- `mgit-repo-create.fn.sh` sends nothing where one of the organizations is not in the project's `MGIT_ORG_LIST` or `MGIT_ORG`.
- `forgejo-seed` titles each account SSH key with the key's own comment. Forgejo refuses a second key under a used title, and the seed accepts that refusal as done.

## Generated forge seed CSVs

`builders/image-prepare/3880-forge-seed-csvs.sh` writes `users.csv`, `users.sshkeys.csv`, `users.aliases.csv`, `teams.members.csv` and the mark `users.csv.generated` for each forge project that declares `image-prepare:forge-seed-csvs`. They go to the project's export folder, and the project takes them with `image-prepare:sync-export-files:<project path>:forgejo-data` in `Provides`. The export folder is copied after the source files, so a generated file overwrites a hand-written one under `data/forgejo-data/`.

With the mark in the seed data folder, `forgejo-seed` leaves out the lists `forgejo-accounts` writes from the host accounts.

The forge users are the account projects reached by the forge project's requirements—including through non-account projects such as `client.deploy-*`—and behind its `image-prepare:forge-seed-csvs:users:accounts/<name>` declarations, groups and dependencies followed. A declared user gets no host account. A project with an `mdci-account:username` line is one user. The lines stand in `Declares`. Where a project has none, its `install-user-` lines in `Provides` are read. A project that has both forms with different values is refused.

| `Declares` line of the user project | CSV column | rule |
| --- | --- | --- |
| `mdci-account:forge-login:<login>` | `username` in all three files | optional |
| `mdci-account:email:<address>` | `users.csv` `email`; its name before `@` is `username` where no forge login stands | exactly one |
| `mdci-account:fullname:<name>` | `users.csv` `fullname` | exactly one, `+` is a space |
| `mdci-account:google-oauth2-id:<id>` | `users.csv` `google_oauth2_id` | at most one, `null` when absent |
| `mdci-account:ssh-key:<path>` | `users.sshkeys.csv` `key` | any number, one row a key line of the file |
| `mdci-account:email-alias:<address>` | `users.aliases.csv` `email` | any number, a further address of the user; an address declared twice is refused; the seed adds it and never removes one |

- A key with no comment takes the login as its comment. Where two keys of one user share the first word of the comment, each gets `:<key file name>` after that word.
- `is_admin` is `true` for an account required with the `:admins` tag anywhere in the requirements that reach the forge project.
- A sixth column `readers` is written for an account required with the `:readers` tag, and left out otherwise.
- `image-prepare:forge-seed-csvs:team:<team>:accounts/<name>` in `Declares` puts the users behind `accounts/<name>` in `<team>`. Lines naming one team add up. A team holds only forge users.
- Every account reached by the forge project's requirements is a member of `maintainers`. A declared user is not, unless a team line names it.
- Rows are sorted by login, then keys in line order, and teams by name.
- A missing key file, a line that is no public key, a missing name or mail line, a comma, quote or backslash in a value, two accounts under one login, two keys of one user under one title, or an unprovided `accounts/` value stops the build, with no CSV of that forge written.

## Forge secrets across deploys

- The deploy syncs the shipped `app.ini` over the live one. `host/install/common-mgit.fill-conf.txt` and `host/install/common-mgit.keep-secrets.txt` run in the staged conf folder before that sync.
- The keep step puts the server's `INTERNAL_TOKEN`, `LFS_JWT_SECRET` and `JWT_SECRET` where the shipped file says `TBD`. A value the instance ships is left as shipped.
- On a first install there is no live conf: `INTERNAL_TOKEN` is generated by the restart fragment, the two others by Forgejo.
- A failed patch script is reported by the deploy and does not stop it. The sync then writes what is staged.
- So the fill step, with a needed variable missing, stages the live conf. On a first install the placeholders stay, and the forge does not start.
