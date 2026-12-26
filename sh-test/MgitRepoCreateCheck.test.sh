#!/usr/bin/env bash
#
# The forge host carries a command that creates private repositories under an
# organisation through the forge's own API, with the standing admin token the
# machine keeps beside the conf, and a command of this package runs it over the forge project’s ssh target.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
repoCommand="$machineRoot/data/os-commands/mgit-repo-create"
instanceScript="$machineRoot/sh-scripts/mgit-repo-create.fn.sh"
failCount=0

for checkRow in \
	"command file exists|[ -f \"$repoCommand\" ]" \
	"command runs under sh|sh -n \"$repoCommand\"" \
	"token comes from the standing token file|grep -q 'api-token' \"$repoCommand\"" \
	"repositories are created private|grep -q '\"private\":true' \"$repoCommand\"" \
	"the orgs repos endpoint is used|grep -q '/orgs/.*/repos' \"$repoCommand\"" \
	"an existing repository is not a failure|grep -q '409' \"$repoCommand\"" \
	"a failed create exits non-zero|grep -q 'exit 1' \"$repoCommand\"" \
	"the token file is read with cat, not a bash-only form|! grep -F '\$( <' \"$repoCommand\"" \
	"no token value is printed|! grep -E 'echo.*\\\$TOKEN|printf.*\\\$TOKEN' \"$repoCommand\"" \
	"instance script exists|[ -f \"$instanceScript\" ]" \
	"instance script runs under sh|bash -n \"$instanceScript\"" \
	"instance script sends the command over ssh|grep -q 'ShellTo' \"$instanceScript\"" \
	"instance script holds no token|! grep -qiE 'token=\"[0-9a-f]{20,}' \"$instanceScript\"" \
; do
	checkName="${checkRow%%|*}"
	if ( eval "${checkRow#*|}" ) > /dev/null 2>&1 ; then
		echo "ok   $checkName"
	else
		echo "FAIL $checkName"
		failCount=$(( failCount + 1 ))
	fi
done

checkRoot="$( mktemp -d "$machineRoot/sh-test/MgitRepoCreateCheck.XXXXXX" )"
trap 'rm -rf -- "$checkRoot"' EXIT
printf '%s\n' '#!/bin/sh' '[ "$2" != rig-broken ] || exit 1' '[ "$2" != rig-empty ] || exit 0' 'echo "export MGIT_ORG=rig-old"' "printf 'export MGIT_ORG_LIST=%s\\n' \"\$'rig-one\\\\nrig-two'\"" > "$checkRoot/DeployProjectSsh.fn.sh"
printf '%s\n' '#!/bin/sh' 'cat > /dev/null' 'echo sent' > "$checkRoot/ShellTo.fn.sh"
chmod 755 "$checkRoot/DeployProjectSsh.fn.sh" "$checkRoot/ShellTo.fn.sh"
repoRun() {
	local runOut runRc=0
	runOut="$( env MGIT_ORG=rig-env MGIT_ORG_LIST=rig-env PATH="$checkRoot:$PATH" bash "$instanceScript" "$@" 2> /dev/null )" || runRc=$?
	echo "$runRc ${runOut:-none}"
}
for checkRow in \
	"an org of the list is sent|0 sent|rig-prj rig-one/a rig-two/b" \
	"the org of MGIT_ORG is sent|0 sent|rig-prj rig-old/a" \
	"an org outside the list stops the whole call|1 none|rig-prj rig-one/a rig-other/b" \
	"an org from the caller’s own environment is not in the list|1 none|rig-prj rig-env/a" \
	"a project that cannot be read sends nothing|1 none|rig-broken rig-one/a" \
	"a repository with no org is not sent where no org is named|1 none|rig-empty /a" \
; do
	IFS='|' read -r checkName checkWant checkArgs <<< "$checkRow"
	checkGot="$( repoRun $checkArgs )"
	if [ "$checkGot" = "$checkWant" ] ; then
		echo "ok   $checkName"
	else
		echo "FAIL $checkName: got $checkGot"
		failCount=$(( failCount + 1 ))
	fi
done

[ "$failCount" -eq 0 ] || { echo "$failCount check(s) failed" ; exit 1 ; }
echo "all checks passed"
