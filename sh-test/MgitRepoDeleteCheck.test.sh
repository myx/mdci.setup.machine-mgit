#!/usr/bin/env bash
#
# The forge host carries a command that deletes repositories of an organisation
# through the forge's own API, with the standing admin token the machine keeps
# beside the conf. It deletes only with --delete as its first word, and a command
# of this package runs it over the forge project's ssh target.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
repoCommand="$machineRoot/data/os-commands/mgit-repo-delete"
instanceScript="$machineRoot/sh-scripts/mgit-repo-delete.fn.sh"
failCount=0

checkRow() {
	if [ "$2" = "$3" ] ; then
		echo "ok   $1"
	else
		echo "FAIL $1: got $2, want $3"
		failCount=$(( failCount + 1 ))
	fi
}

checkRow "command file exists and is executable" "$( [ -x "$repoCommand" ] && echo yes || echo no )" yes
checkRow "command parses under sh" "$( cat "$repoCommand" 2> /dev/null | sh -n 2> /dev/null && echo yes || echo no )" yes
checkRow "instance script exists and is executable" "$( [ -x "$instanceScript" ] && echo yes || echo no )" yes
checkRow "instance script parses under bash" "$( bash -n "$instanceScript" 2> /dev/null && echo yes || echo no )" yes

checkRoot="$( mktemp -d "${TMPDIR:-/tmp}/MgitRepoDeleteCheck.XXXXXX" )"
trap 'rm -rf -- "$checkRoot"' EXIT
mkdir -p "$checkRoot/bin" "$checkRoot/forgejo"
printf '%s\n' '#!/bin/sh' 'cat > /dev/null' 'echo "$@" >> "$RIG_ROOT/curl.log"' 'printf "%s" "${RIG_HTTP_CODE:-204}"' > "$checkRoot/bin/curl"
chmod 755 "$checkRoot/bin/curl"
sed "s|/usr/local/etc/forgejo|$checkRoot/forgejo|g" "$repoCommand" > "$checkRoot/mgit-repo-delete" 2> /dev/null || :

hostRun() {
	local runCode="$1" runOut runRc=0
	shift
	rm -f "$checkRoot/curl.log"
	runOut="$( env PATH="$checkRoot/bin:$PATH" RIG_ROOT="$checkRoot" RIG_HTTP_CODE="$runCode" FORGEJO_API=http://rig.invalid/api/v1 sh "$checkRoot/mgit-repo-delete" "$@" 2> /dev/null )" || runRc=$?
	echo "$runRc|${runOut:-none}|$( [ -e "$checkRoot/curl.log" ] && echo called || echo quiet )"
}

checkRow "no token on the host: refused, the forge is not called" "$( hostRun 204 --delete rig-one/a )" '1|none|quiet'
printf '%s\n' rig-token-value > "$checkRoot/forgejo/api-token"
checkRow "no --delete: the syntax, the forge is not called" "$( hostRun 204 rig-one/a )" '1|none|quiet'
checkRow "--delete after the name is no go: the forge is not called" "$( hostRun 204 rig-one/a --delete )" '1|none|quiet'
checkRow "--delete with no repository: the forge is not called" "$( hostRun 204 --delete )" '1|none|quiet'
checkRow "one name that is not org/name stops the whole call before any delete" "$( hostRun 204 --delete rig-one/a rig-two )" '1|none|quiet'
checkRow "a deleted repository is reported" "$( hostRun 204 --delete rig-one/a )" '0|mgit-repo-delete: deleted rig-one/a|called'
checkRow "the call is a DELETE of that repository" "$( grep -c -- '-X DELETE .*http://rig.invalid/api/v1/repos/rig-one/a$' "$checkRoot/curl.log" )" 1
checkRow "a repository that is not there is no failure" "$( hostRun 404 --delete rig-one/a )" '0|mgit-repo-delete: absent rig-one/a|called'
checkRow "any other answer stops with an error" "$( hostRun 500 --delete rig-one/a )" '1|none|called'
checkRow "the token is never an argument of the call" "$( grep -c 'rig-token-value' "$checkRoot/curl.log" )" 0

printf '%s\n' '#!/bin/sh' '[ "$2" != rig-broken ] || exit 1' 'echo "export MGIT_ORG=rig-old"' "printf 'export MGIT_ORG_LIST=%s\\n' \"\$'rig-one\\\\nrig-two'\"" > "$checkRoot/bin/DeployProjectSsh.fn.sh"
printf '%s\n' '#!/bin/sh' 'sed -n 1p' > "$checkRoot/bin/ShellTo.fn.sh"
chmod 755 "$checkRoot/bin/DeployProjectSsh.fn.sh" "$checkRoot/bin/ShellTo.fn.sh"
rigRun() {
	local runOut runRc=0
	runOut="$( env MGIT_ORG=rig-env MGIT_ORG_LIST=rig-env PATH="$checkRoot/bin:$PATH" bash "$instanceScript" "$@" 2> /dev/null )" || runRc=$?
	echo "$runRc|${runOut:-none}"
}
checkRow "a repository of the project's orgs is sent, with the go word first" "$( rigRun rig-prj --delete rig-one/a rig-old/b )" '0|set -- --delete rig-one/a rig-old/b'
checkRow "no --delete after the project: nothing is sent" "$( rigRun rig-prj rig-one/a )" '1|none'
checkRow "an org outside the project's list stops the whole call" "$( rigRun rig-prj --delete rig-one/a rig-other/b )" '1|none'
checkRow "an org from the caller's own environment is not in the list" "$( rigRun rig-prj --delete rig-env/a )" '1|none'
checkRow "a project that cannot be read sends nothing" "$( rigRun rig-broken --delete rig-one/a )" '1|none'

[ "$failCount" -eq 0 ] || { echo "$failCount check(s) failed" ; exit 1 ; }
echo "all checks passed"
