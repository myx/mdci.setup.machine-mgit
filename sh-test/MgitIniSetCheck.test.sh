#!/usr/bin/env bash
#
# forgejo-ini-set <file> <section> <key> <value> sets one key of one section of the forge config and
# changes nothing else. The restart fragment uses it for the sign-in settings the role owns: a Google
# sign-in is linked to the forge user that holds its mail address, and no unknown address gets an account.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
iniCommand="$machineRoot/data/os-commands/forgejo-ini-set"
restartScript="$machineRoot/host/install/common-mgit.restart.txt"
checkRoot="$( mktemp -d "$machineRoot/sh-test/MgitIniSetCheck.XXXXXX" )"
trap 'rm -rf -- "$checkRoot"' EXIT
failCount=0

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
checkFlat() { tr '\n' '|' < "$1" 2> /dev/null || : ; }

checkAssert "the command file stands, executable" "$( [ -x "$iniCommand" ] && echo yes || echo no )" "yes"

for checkShell in sh dash ; do
	command -v "$checkShell" > /dev/null 2>&1 || { echo "skip [$checkShell] is not on this machine" ; continue ; }
	checkFile="$checkRoot/app-$checkShell.ini"

	printf '%s\n' 'APP_NAME = Rig' '' '[service]' 'DISABLE_REGISTRATION = true' '' '[log]' 'LEVEL = Info' > "$checkFile"
	checkRc=0 ; "$checkShell" "$iniCommand" "$checkFile" oauth2_client ACCOUNT_LINKING auto || checkRc=$?
	checkAssert "[$checkShell] a section the file lacks is added at its end, with the key" \
		"$checkRc $( checkFlat "$checkFile" )" "0 APP_NAME = Rig||[service]|DISABLE_REGISTRATION = true||[log]|LEVEL = Info||[oauth2_client]|ACCOUNT_LINKING = auto|"

	checkRc=0 ; "$checkShell" "$iniCommand" "$checkFile" service REGISTER_EMAIL_CONFIRM false || checkRc=$?
	checkAssert "[$checkShell] a key the section lacks is added under the section head, and the other sections stay" \
		"$checkRc $( checkFlat "$checkFile" )" "0 APP_NAME = Rig||[service]|REGISTER_EMAIL_CONFIRM = false|DISABLE_REGISTRATION = true||[log]|LEVEL = Info||[oauth2_client]|ACCOUNT_LINKING = auto|"

	printf '%s\n' '[oauth2_client]' ';ACCOUNT_LINKING = login' 'ACCOUNT_LINKING=login' 'USERNAME = nickname' 'ACCOUNT_LINKING = disabled' '[other]' 'ACCOUNT_LINKING = keep' > "$checkFile"
	checkRc=0 ; "$checkShell" "$iniCommand" "$checkFile" oauth2_client ACCOUNT_LINKING auto || checkRc=$?
	checkAssert "[$checkShell] a key the section holds is set where it first stands, a second line of it goes, a comment and another section stay" \
		"$checkRc $( checkFlat "$checkFile" )" "0 [oauth2_client]|;ACCOUNT_LINKING = login|ACCOUNT_LINKING = auto|USERNAME = nickname|[other]|ACCOUNT_LINKING = keep|"

	cp "$checkFile" "$checkFile.before" ; touch -t 202601010000 "$checkFile"
	checkStamp="$( ls -l "$checkFile" )"
	checkRc=0 ; "$checkShell" "$iniCommand" "$checkFile" oauth2_client ACCOUNT_LINKING auto || checkRc=$?
	checkAssert "[$checkShell] a key that already holds the value leaves the file unwritten" \
		"$checkRc $( cmp -s "$checkFile" "$checkFile.before" && echo same ) $( [ "$( ls -l "$checkFile" )" = "$checkStamp" ] && echo unwritten )" "0 same unwritten"
	checkAssert "[$checkShell] no working file is left beside the config" "$( ls "$checkRoot" | grep -c "^app-$checkShell\.ini\.[A-Za-z0-9]*$" || : )" "1"

	checkRc=0 ; "$checkShell" "$iniCommand" "$checkFile" oauth2_client 'bad key' auto 2> /dev/null || checkRc=$?
	checkAssert "[$checkShell] a key that is no setting name is refused, and the file stays" "$checkRc $( cmp -s "$checkFile" "$checkFile.before" && echo same )" "1 same"
	checkRc=0 ; "$checkShell" "$iniCommand" "$checkRoot/absent.ini" oauth2_client ACCOUNT_LINKING auto 2> /dev/null || checkRc=$?
	checkAssert "[$checkShell] a file that is not there is refused, and none is made" "$checkRc $( [ -e "$checkRoot/absent.ini" ] && echo made || echo none )" "1 none"
	checkRc=0 ; "$checkShell" "$iniCommand" "$checkFile" oauth2_client ACCOUNT_LINKING > /dev/null 2>&1 || checkRc=$?
	checkAssert "[$checkShell] with a word missing it exits 1" "$checkRc" "1"
done

checkAssert "the restart fragment links a Google sign-in to the forge user that holds its mail address" \
	"$( grep -c -F '/usr/local/sbin/forgejo-ini-set /usr/local/etc/forgejo/conf/app.ini oauth2_client ACCOUNT_LINKING auto' "$restartScript" || : )" "1"
checkAssert "the restart fragment gives no account to an address no forge user holds" \
	"$( grep -c -F '/usr/local/sbin/forgejo-ini-set /usr/local/etc/forgejo/conf/app.ini oauth2_client ENABLE_AUTO_REGISTRATION false' "$restartScript" || : )" "1"
checkAssert "the restart fragment sets them before it restarts the forge" \
	"$( awk '/forgejo-ini-set .* ACCOUNT_LINKING auto$/ { seenSet = NR ; } /service forgejo restart/ { print ( seenSet && seenSet < NR ) ? "before" : "not before" ; exit ; }' "$restartScript" )" "before"

[ "$failCount" -eq 0 ] || { echo "$failCount check(s) failed" ; exit 1 ; }
echo "all checks passed"
