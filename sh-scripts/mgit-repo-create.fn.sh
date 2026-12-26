#!/usr/bin/env bash
## Creates private repositories on a forge: the package's mgit-repo-create runs there over the forge project's ssh target.
## Takes: <forge project> <org>/<name>...

set -e

MgitRepoCreate(){
	local MDSC_CMD="mgit-repo-create"
	local forgeProject="${1:-}"

	[ "$#" -gt 1 ] || { echo "$MDSC_CMD: ⛔ ERROR: usage: mgit-repo-create <forge project> <org>/<name>..." >&2 ; return 1 ; }
	shift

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
		printf 'set --' ; printf ' %q' "$@" ; printf '\n'
		cat "$( dirname "${BASH_SOURCE[0]}" )/../data/os-commands/mgit-repo-create"
	} | ShellTo.fn.sh --ssh-user root "$forgeProject" --execute-stdin
}

case "$0" in
	*/sh-scripts/mgit-repo-create.fn.sh)
		MgitRepoCreate "$@"
	;;
esac
