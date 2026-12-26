#!/usr/bin/env bash
#
# The forge host makes a forge user of every account its deploy installed: forgejo-accounts writes the
# user and key lists from USER_LIST and the host accounts, the restart fragment runs it on every deploy,
# and forgejo-seed reads those lists beside the ones an instance supplies.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
accountsCommand="$machineRoot/data/os-commands/forgejo-accounts"
seedCommand="$machineRoot/data/os-commands/forgejo-seed"
restartScript="$machineRoot/host/install/common-mgit.restart.txt"
checkRoot="$( mktemp -d "$machineRoot/sh-test/MgitAccountsCheck.XXXXXX" )"
trap 'rm -rf -- "$checkRoot"' EXIT
failCount=0

# The stand-ins for the host: two wheel accounts, the deploy account, and one USER_LIST name with no account.
mkdir -p "$checkRoot/bin" "$checkRoot/home/rig-one/.ssh" "$checkRoot/home/rig-two/.ssh" "$checkRoot/home/rig-deploy/.ssh"
printf '%s\n' '#!/bin/sh' 'case "$2" in' \
	"	rig-one) echo \"rig-one:*:1001:1001:Rig One,room 5:$checkRoot/home/rig-one:/bin/sh\" ;;" \
	"	rig-two) echo \"rig-two:*:1002:1002::$checkRoot/home/rig-two:/bin/sh\" ;;" \
	"	rig-deploy) echo \"rig-deploy:*:1003:1003:Rig Deploy:$checkRoot/home/rig-deploy:/bin/sh\" ;;" \
	'	*) exit 2 ;;' 'esac' > "$checkRoot/bin/getent"
printf '%s\n' '#!/bin/sh' 'case "$2" in' '	rig-one) echo "rig-one wheel" ;;' '	*) echo "$2" ;;' 'esac' > "$checkRoot/bin/id"
chmod 755 "$checkRoot/bin/getent" "$checkRoot/bin/id"
printf '%s\n' '# a comment' 'ssh-ed25519 AAAAone rig-one@mac' '' 'ssh-rsa AAAAtwo rig-one@box' > "$checkRoot/home/rig-one/.ssh/authorized_keys"
printf '%s\n' 'ssh-rsa AAAAdeploy' > "$checkRoot/home/rig-deploy/.ssh/authorized_keys"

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

checkAssert "the command file stands, executable" "$( [ -x "$accountsCommand" ] && echo yes || echo no )" "yes"

for checkShell in sh dash ; do
	command -v "$checkShell" > /dev/null 2>&1 || { echo "skip [$checkShell] is not on this machine" ; continue ; }
	checkOut="$checkRoot/out-$checkShell"
	checkRc=0
	PATH="$checkRoot/bin:$PATH" USER_LIST="$( printf '%s\n' rig-one rig-two rig-deploy Rig_Bad rig-gone )" MDCI_USER=rig-deploy \
		USER_EMAIL_LIST="rig-one=one@rig.example rig-onetime=wrong@rig.example" USER_GOOGLE_LIST="rig-one=1001" \
		"$checkShell" "$accountsCommand" "$checkOut" 2> "$checkOut.err" || checkRc=$?
	checkAssert "[$checkShell] it exits 0" "$checkRc" "0"
	checkAssert "[$checkShell] the user list: a header, a wheel account and the deploy account as admins, the declared mail and Google id, and both left empty where none is declared" \
		"$( tr '\n' '|' < "$checkOut/users.csv" 2> /dev/null || : )" \
		"username,fullname,email,is_admin,google_oauth2_id|rig-one,Rig One,one@rig.example,true,1001|rig-two,rig-two,,false,|rig-deploy,Rig Deploy,,true,|"
	checkAssert "[$checkShell] the key list: a header and every authorised key of each account, no comment and no blank line" \
		"$( tr '\n' '|' < "$checkOut/users.sshkeys.csv" 2> /dev/null || : )" \
		"username,key|rig-one,ssh-ed25519 AAAAone rig-one@mac|rig-one,ssh-rsa AAAAtwo rig-one@box|rig-deploy,ssh-rsa AAAAdeploy|"
	checkAssert "[$checkShell] the group list: a header, and every account a maintainer, admin or not" \
		"$( tr '\n' '|' < "$checkOut/teams.members.csv" 2> /dev/null || : )" \
		"team,member|maintainers,rig-one|maintainers,rig-two|maintainers,rig-deploy|"
	checkAssert "[$checkShell] a name that is no forge user name and a name with no host account are each skipped with a warning" \
		"$( grep -c 'WARNING: account Rig_Bad ' "$checkOut.err" || : ) $( grep -c 'WARNING: account rig-gone ' "$checkOut.err" || : )" "1 1"
	checkRc=0
	PATH="$checkRoot/bin:$PATH" USER_LIST= "$checkShell" "$accountsCommand" "$checkRoot/empty-$checkShell" 2> /dev/null || checkRc=$?
	checkAssert "[$checkShell] with no USER_LIST it exits 0 and writes the headers alone" \
		"$checkRc $( tr '\n' '|' < "$checkRoot/empty-$checkShell/users.csv" 2> /dev/null || : )" "0 username,fullname,email,is_admin,google_oauth2_id|"
	checkRc=0
	"$checkShell" "$accountsCommand" > /dev/null 2>&1 || checkRc=$?
	checkAssert "[$checkShell] with no folder it exits 1" "$checkRc" "1"
done

checkAssert "the restart fragment writes the account lists before it seeds" \
	"$( awk '/^\/usr\/local\/sbin\/forgejo-accounts \/usr\/local\/etc\/forgejo\/accounts$/ { seenAccounts = NR ; } /^\/usr\/local\/sbin\/forgejo-seed$/ { print ( seenAccounts && seenAccounts < NR ) ? "before" : "not before" ; }' "$restartScript" )" "before"
checkAssert "the seed parses under sh" "$( sh -n "$seedCommand" 2>&1 && echo ok )" "ok"
checkAssert "the seed reads the users and the keys of the account lists beside the instance’s own" \
	"$( grep -c -F '"$SEED_DATA/users.csv" "$SEED_ACCOUNTS/users.csv"' "$seedCommand" || : ) $( grep -c -F '"$SEED_DATA/users.sshkeys.csv" "$SEED_ACCOUNTS/users.sshkeys.csv"' "$seedCommand" || : )" "1 1"
checkAssert "the seed reads the group members of the account lists beside the instance’s own" \
	"$( grep -c -F '"$SEED_DATA/teams.members.csv" "$SEED_ACCOUNTS/teams.members.csv"' "$seedCommand" || : )" "1"
checkAssert "the seed reads the forge user back once, and sets the mail, the sign-in name and its source from what it kept" \
	"$( grep -c -F '"$API/users/$username"' "$seedCommand" || : ) $( grep -c -F '"$userEmail" "$fullname" "$userLogin" "$userSource"' "$seedCommand" || : )" "1 1"
checkAssert "the seed makes up no mail address: a new user is made only where its row declares one" \
	"$( grep -c -F '$username@$HOSTNAME' "$seedCommand" || : ) $( grep -c -F '[ -z "$email" ] || api_call POST "$API/admin/users"' "$seedCommand" || : )" "0 1"
checkAssert "a row with no mail address, for a user the forge does not hold, makes none and says so" \
	"$( grep -c -F 'WARNING: no mail address is declared for $username and the forge holds no such user: none is made' "$seedCommand" || : )" "1"
checkAssert "a group member or a key of a user the forge does not hold is passed over" \
	"$( grep -c -F '"$API/teams/$teamId/members/$member" "204 404 422"' "$seedCommand" || : ) $( grep -c -F '"$API/admin/users/$username/keys" "200 201 404 422"' "$seedCommand" || : )" "1 1"
checkAssert "the seed keeps the account it acts as a site admin, whatever a list says of it" \
	"$( grep -c -F '[ "$username" != "$ADMIN" ] || admin=true' "$seedCommand" || : )" "1"
checkAssert "the seed stops before the lists, naming the fault, where the account it acts as is no site admin" \
	"$( awk '/is no site admin/ { seenFault = NR ; } /^for seedFile in "\$SEED_DATA\/users.csv"/ { print ( seenFault && seenFault < NR ) ? "before" : "not before" ; exit ; }' "$seedCommand" )" "before"
checkAssert "the seed runs where the account lists alone hold users" \
	"$( grep -c -F '[ -s "$SEED_DATA/users.csv" ] || [ -s "$SEED_ACCOUNTS/users.csv" ] || exit 0' "$seedCommand" || : )" "1"

checkAssert "with no rst.env the seed acts as the account every forge holds" \
	"$( grep -c -F 'ADMIN="${FORGEJO_ADMIN_USER:-mdci-bot}"' "$seedCommand" || : )" "1"

mkdir -p "$checkRoot/seed-bin" "$checkRoot/seed-data"
printf '%s\n' 'username,fullname,email,is_admin,google_oauth2_id' > "$checkRoot/seed-data/users.csv"
: > "$checkRoot/seed-data/users.csv.generated"
printf '%s\n' rig-token > "$checkRoot/seed-token"
sed "s|^TOKEN_FILE=.*|TOKEN_FILE=$checkRoot/seed-token|" "$seedCommand" > "$checkRoot/seed-copy"
printf '%s\n' '#!/bin/sh' 'for rigWord in "$@" ; do' '	case "$rigWord" in' \
	'		-w) rigCode=yes ;;' \
	'		*/orgs) printf "%s\n" "$@" | grep -o "\"username\":\"[^\"]*\"" | cut -d\" -f4 >> "$RIG_LOG" ;;' \
	'		*/teams\?*) rigList=yes ;;' '	esac' 'done' \
	'[ -z "${rigList-}" ] || echo "[{\"name\":\"maintainers\",\"id\":1},{\"name\":\"contributors\",\"id\":2}]"' \
	'[ -z "${rigCode-}" ] || echo 200' > "$checkRoot/seed-bin/curl"
printf '%s\n' '#!/bin/sh' > "$checkRoot/seed-bin/su"
chmod 755 "$checkRoot/seed-bin/curl" "$checkRoot/seed-bin/su"
seedOrgs() {
	: > "$checkRoot/seed-log"
	env -u MGIT_ORG -u MGIT_ORG_LIST "$@" PATH="$checkRoot/seed-bin:$PATH" DATA_PATH="$checkRoot/seed-data" RIG_LOG="$checkRoot/seed-log" \
		sh "$checkRoot/seed-copy" > "$checkRoot/seed-out" 2>&1 || echo "exit $?"
	tr '\n' ' ' < "$checkRoot/seed-log"
}
checkAssert "the seed makes each org of MGIT_ORG_LIST" "$( seedOrgs MGIT_ORG_LIST="$( printf '%s\n' rig-one rig-two )" )" "rig-one rig-two "
checkAssert "the seed takes MGIT_ORG alone as a list of one" "$( seedOrgs MGIT_ORG=rig-old )" "rig-old "
checkAssert "the seed makes no org where the instance names none" "$( seedOrgs )" ""

printf '%s\n' '#!/bin/sh' 'for rigWord in "$@" ; do' '	case "$rigWord" in' \
	'		-w) rigCode=yes ;;' \
	'		*/teams\?*) rigList=yes ;;' \
	'		*/orgs/*/teams) rigOrg="${rigWord%/teams}" ;;' \
	'		*\"special\"*) rigSpecial=yes ;;' \
	'		*/members/*) echo "${rigWord##*/teams/}" >> "$RIG_LOG" ; rigStatus=204 ;;' '	esac' 'done' \
	'[ -z "${rigSpecial-}" ] || [ -z "${rigOrg-}" ] || echo "special@${rigOrg##*/}" >> "$RIG_LOG"' \
	'[ -z "${rigList-}" ] || echo "[{\"name\":\"maintainers\",\"id\":1},{\"name\":\"contributors\",\"id\":2},{\"name\":\"special\",\"id\":3}]"' \
	'[ -z "${rigCode-}" ] || echo "${rigStatus:-200}"' > "$checkRoot/seed-bin/curl"
printf '%s\n' 'team,member' 'maintainers,u-all' 'rig-one/special,u-one' 'rig-two/maintainers,u-two' > "$checkRoot/seed-data/teams.members.csv"
checkAssert "a group row with an org is taken for that org alone, one with none for every org" \
	"$( seedOrgs MGIT_ORG_LIST="$( printf '%s\n' rig-one rig-two )" )" \
	"1/members/u-all special@rig-one 3/members/u-one 1/members/u-all 1/members/u-two "

[ "$failCount" -eq 0 ] || { echo "$failCount check(s) failed" ; exit 1 ; }
echo "all checks passed"
