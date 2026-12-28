#!/usr/bin/env bash
## Deletes repositories on a forge, for good: the package's mgit-repo-delete runs there over the forge project's ssh target.
## Takes: <forge project> --delete <org>/<name>...

set -e

MgitRepoDelete(){
	local MDSC_CMD="mgit-repo-delete"
	local forgeProject="${1:-}"

	[ "${2:-}" = --delete ] && [ "$#" -gt 2 ] || { echo "$MDSC_CMD: ⛔ ERROR: usage: mgit-repo-delete <forge project> --delete <org>/<name>..." >&2 ; return 1 ; }
	shift 2

	local projectVars orgList repoSpec
	projectVars="$( DeployProjectSsh.fn.sh --project "$forgeProject" --print-context-variables --export )" || return 1
	orgList="$( unset MGIT_ORG MGIT_ORG_LIST ; eval "$projectVars" ; echo ${MGIT_ORG_LIST-} ${MGIT_ORG-} )"
	for repoSpec in "$@" ; do
		case " $orgList " in
			(*" ${repoSpec%%/*} "*) [ -z "${repoSpec%%/*}" ] || continue ;;
		esac
		echo "$MDSC_CMD: ⛔ ERROR: ${repoSpec%%/*} is no org of $forgeProject, which names: ${orgList:-none}" >&2 ; return 1
	done

	{
		printf 'set -- --delete' ; printf ' %q' "$@" ; printf '\n'
		cat "$( dirname "${BASH_SOURCE[0]}" )/../data/os-commands/mgit-repo-delete"
	} | ShellTo.fn.sh --ssh-user root "$forgeProject" --execute-stdin
}

case "$0" in
	*/sh-scripts/mgit-repo-delete.fn.sh)
		MgitRepoDelete "$@"
	;;
esac
