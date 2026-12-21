#!/usr/bin/env bash
## Registers a public key as a read-write deploy key on repositories of a forge, <org>/* for a whole organisation:
## the package's mgit-repo-key runs there over the forge project's ssh target.
## Takes: <forge project> <title> <public key file> <org>/<name>...

set -e

MgitRepoKey(){
	local MDSC_CMD="mgit-repo-key"
	local forgeProject="${1:-}" keyTitle="${2:-}" keyFile="${3:-}" keyLine

	[ "$#" -gt 3 ] && [ -r "$keyFile" ] || { echo "$MDSC_CMD: ⛔ ERROR: usage: mgit-repo-key <forge project> <title> <public key file> <org>/<name>..." >&2 ; return 1 ; }
	IFS= read -r keyLine < "$keyFile"
	shift 3

	{
		printf 'keyTitle=%q\nkeyLine=%q\n' "$keyTitle" "$keyLine"
		printf 'set --' ; printf ' %q' "$@" ; printf '\n'
		cat "$( dirname "${BASH_SOURCE[0]}" )/../data/os-commands/mgit-repo-key"
	} | ShellTo.fn.sh --ssh-user root "$forgeProject" --execute-stdin
}

case "$0" in
	*/sh-scripts/mgit-repo-key.fn.sh)
		MgitRepoKey "$@"
	;;
esac
