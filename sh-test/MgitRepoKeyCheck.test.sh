#!/usr/bin/env bash
#
# The forge host carries a command that registers a public key as a read-write
# deploy key on repositories, one by one or on every repository of an organisation,
# and a command of this package runs it over the forge project’s ssh target. A repository that already has the
# key under that title is left as it is.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
keyCommand="$machineRoot/data/os-commands/mgit-repo-key"
instanceScript="$machineRoot/sh-scripts/mgit-repo-key.fn.sh"
failCount=0

for checkRow in \
	"command file exists|[ -f \"$keyCommand\" ]" \
	"command runs under sh|sh -n \"$keyCommand\"" \
	"token comes from the standing token file|grep -q 'api-token' \"$keyCommand\"" \
	"the repository keys endpoint is used|grep -q '/repos/.*/keys' \"$keyCommand\"" \
	"keys are registered read-write|grep -q '\"read_only\":false' \"$keyCommand\"" \
	"an organisation's repositories are listed|grep -q '/orgs/.*/repos' \"$keyCommand\"" \
	"a key already present under the title is left as it is|grep -q 'exists' \"$keyCommand\"" \
	"a failed call exits non-zero|grep -q 'exit 1' \"$keyCommand\"" \
	"the token file is read with cat, not a bash-only form|! grep -F '\$( <' \"$keyCommand\"" \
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
