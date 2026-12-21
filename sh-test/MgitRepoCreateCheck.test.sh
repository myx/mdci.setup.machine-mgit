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

[ "$failCount" -eq 0 ] || { echo "$failCount check(s) failed" ; exit 1 ; }
echo "all checks passed"
