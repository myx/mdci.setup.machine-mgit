#!/usr/bin/env bash
#
# The restart fragment of the forge host sets the Google sign-in source only from client settings the
# instance gives. With none given it leaves a source the forge holds as it is, and adds none.
# The fragment runs here against stand-ins: no host, no forge and no service is reached.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
restartScript="$machineRoot/host/install/common-mgit.restart.txt"
checkRoot="$( mktemp -d "$machineRoot/sh-test/MgitRestartOauthCheck.XXXXXX" )"
trap 'rm -rf -- "$checkRoot"' EXIT
failCount=0

# The stand-ins: every command the fragment calls records its words, and the sign-in list answers from a file.
mkdir -p "$checkRoot/bin"
for checkName in sysrc chown service sleep forgejo forgejo-ini-set forgejo-accounts forgejo-seed ; do
	printf '%s\n' '#!/bin/sh' "echo \"$checkName \$*\" >> \"\$CHECK_LOG\"" > "$checkRoot/bin/$checkName"
done
printf '%s\n' '#!/bin/sh' 'echo "su $*" >> "$CHECK_LOG"' 'case "$*" in' '	*"auth list"*) cat "$CHECK_SOURCES" ;;' 'esac' > "$checkRoot/bin/su"
chmod 755 "$checkRoot/bin"/*
# The two commands the fragment calls by their installed path are met by their stand-ins.
sed 's|^/usr/local/sbin/||' "$restartScript" > "$checkRoot/restart.txt"

checkAssert() {
	if [ "$2" = "$3" ] ; then
		echo "ok   $1"
	else
		echo "FAIL $1"
		echo "     got:    $2"
		echo "     wanted: $3"
		failCount=$(( failCount + 1 ))
	fi
}

# $1 the case name, $2 the sign-in list the forge answers, then the settings as NAME=value words
checkRun() {
	checkCase="$1" ; printf '%s' "$2" > "$checkRoot/$1.sources" ; shift 2
	: > "$checkRoot/$checkCase.log"
	checkRc=0
	env PATH="$checkRoot/bin:$PATH" CHECK_LOG="$checkRoot/$checkCase.log" CHECK_SOURCES="$checkRoot/$checkCase.sources" "$@" \
		"$checkShell" "$checkRoot/restart.txt" > "$checkRoot/$checkCase.out" 2> "$checkRoot/$checkCase.err" || checkRc=$?
}
checkCount() { grep -c -e "$2" "$checkRoot/$1" || : ; }

checkHeld="$( printf '1\tGoogle\tOAuth2\tEnabled\n' )"

for checkShell in sh dash ; do
	command -v "$checkShell" > /dev/null 2>&1 || { echo "skip [$checkShell] is not on this machine" ; continue ; }

	checkRun "$checkShell-held-unset" "$checkHeld"
	checkAssert "[$checkShell] no settings, a source held: it exits 0" "$checkRc" "0"
	checkAssert "[$checkShell] no settings, a source held: the source is neither updated nor added" \
		"$( checkCount "$checkShell-held-unset.log" 'update-oauth' ) $( checkCount "$checkShell-held-unset.log" 'add-oauth' )" "0 0"
	checkAssert "[$checkShell] no settings: one warning says the source is left as it is" \
		"$( checkCount "$checkShell-held-unset.err" 'WARNING: .*the Google sign-in source is left as it is' )" "1"
	checkAssert "[$checkShell] no settings: the account lists are still written and seeded" \
		"$( checkCount "$checkShell-held-unset.log" '^forgejo-accounts /usr/local/etc/forgejo/accounts$' ) $( checkCount "$checkShell-held-unset.log" '^forgejo-seed' )" "1 1"

	checkRun "$checkShell-none-unset" ""
	checkAssert "[$checkShell] no settings, no source: none is added" \
		"$checkRc $( checkCount "$checkShell-none-unset.log" 'add-oauth' )" "0 0"

	checkRun "$checkShell-half" "$checkHeld" MGIT_OAUTH_CLIENT_ID=rig-client-id
	checkAssert "[$checkShell] one setting of the two: the source is left as it is" \
		"$checkRc $( checkCount "$checkShell-half.log" 'update-oauth' )" "0 0"

	checkRun "$checkShell-held-set" "$checkHeld" MGIT_OAUTH_CLIENT_ID=rig-client-id MGIT_OAUTH_CLIENT_SECRET=rig-client-secret
	checkAssert "[$checkShell] both settings, a source held: it is updated once, by its id, with the given key" \
		"$checkRc $( checkCount "$checkShell-held-set.log" "update-oauth --id 1 .*--key 'rig-client-id'" ) $( checkCount "$checkShell-held-set.log" 'add-oauth' )" "0 1 0"

	checkRun "$checkShell-none-set" "" MGIT_OAUTH_CLIENT_ID=rig-client-id MGIT_OAUTH_CLIENT_SECRET=rig-client-secret
	checkAssert "[$checkShell] both settings, no source: one is added with the given key" \
		"$checkRc $( checkCount "$checkShell-none-set.log" "add-oauth .*--key 'rig-client-id'" ) $( checkCount "$checkShell-none-set.log" 'update-oauth' )" "0 1 0"
	checkAssert "[$checkShell] both settings: no warning" "$( checkCount "$checkShell-none-set.err" 'WARNING' )" "0"

	# a running forge holds the source it started with, so the last restart follows the change
	for checkName in held-set none-set ; do
		checkAssert "[$checkShell] $checkName: the forge is restarted after the source is changed" \
			"$( grep -E -e '-oauth |^service forgejo restart' "$checkRoot/$checkShell-$checkName.log" | tail -n 1 | cut -d' ' -f1-3 )" "service forgejo restart"
	done
	checkAssert "[$checkShell] no settings: the forge is restarted once" "$( checkCount "$checkShell-held-unset.log" '^service forgejo restart' )" "1"
done

[ "$failCount" -eq 0 ] || { echo "$failCount check(s) failed" ; exit 1 ; }
echo "all checks passed"
