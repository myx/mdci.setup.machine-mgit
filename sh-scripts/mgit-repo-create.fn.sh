#!/usr/bin/env bash
## Creates private repositories on a forge: the package's mgit-repo-create runs there over the forge project's ssh target.
## Takes: <forge project> <org>/<name>...

set -e

MgitRepoCreate(){
	local MDSC_CMD="mgit-repo-create"
	local forgeProject="${1:-}"

	[ "$#" -gt 1 ] || { echo "$MDSC_CMD: ⛔ ERROR: usage: mgit-repo-create <forge project> <org>/<name>..." >&2 ; return 1 ; }
	shift

	{
		printf 'set --' ; printf ' %q' "$@" ; printf '\n'
		cat "$( dirname "${BASH_SOURCE[0]}" )/../data/os-commands/mgit-repo-create"
	} | ShellTo.fn.sh --ssh-user root "$forgeProject" --execute-stdin
}

case "$0" in
	*/sh-scripts/mgit-repo-create.fn.sh)
		MgitRepoCreate "$@"
	;;
esac
