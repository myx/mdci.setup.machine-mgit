#!/usr/bin/env bash
#
# Fixture account projects in, the three forge seed CSVs out, compared byte for byte.
# The fixtures are indexed by myx.distro's own BuildSingleIndex.awk, and the builder runs over that index.
# Then forgejo-seed runs over stand-ins, with and without a generated list.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
indexProgram="${MDLT_ORIGIN:?}/myx/myx.distro-system/sh-lib/system-context/BuildSingleIndex.awk"
forgeBuilder="$machineRoot/builders/image-prepare/3880-forge-seed-csvs.sh"
failCount=0

fixRoot="$( mktemp -d "${TMPDIR:?}/ForgeSeedCsvs.XXXXXX" )"
trap 'rm -rf -- "$fixRoot"' EXIT

# $1 project name, stdin its project.inf
fixProject(){
	mkdir -p "$fixRoot/source/$1"
	cat > "$fixRoot/source/$1/project.inf"
}
# $1 key file under the source root, the rest one line each
fixKey(){
	local keyFile="$fixRoot/source/$1" ; shift
	mkdir -p "${keyFile%/*}"
	printf '%s\n' "$@" > "$keyFile"
}

fixBuild(){
	rm -rf -- "$fixRoot/source" "$fixRoot/export"
	mkdir -p "$fixRoot/source/myx/mdci-packages-myx/setup.machine-mgit"
	ln -s "$machineRoot/sh-lib" "$fixRoot/source/myx/mdci-packages-myx/setup.machine-mgit/sh-lib"

	fixProject fx/instances/setup.instance-forge.fx.test <<-'EOF'
		Name: setup.instance-forge.fx.test
		Requires: \
			client.deploy-fx \
			accounts/user.fx-robot:readers \

		Declares: \
			image-prepare:forge-seed-csvs \
			image-prepare:forge-seed-csvs:users:accounts/group.fx-infra \
			image-prepare:forge-seed-csvs:users:accounts/group.fx-devel \
			image-prepare:forge-seed-csvs:team:acl-admins:accounts/group.fx-admins \
			image-prepare:forge-seed-csvs:team:acl-developers:accounts/group.fx-infra \
			image-prepare:forge-seed-csvs:team:acl-developers:accounts/group.fx-devel \

	EOF
	fixProject fx/packages/client.deploy-fx <<-'EOF'
		Name: client.deploy-fx
		Requires: \
			accounts/group.fx-admins:admins \
			accounts/user.fx-outsider:admins \

		Provides: \
			client.deploy-fx \

	EOF
	fixProject fx/accounts/group.fx-admins <<-'EOF'
		Name: group.fx-admins
		Requires: \
			accounts/user.fx-alpha:admins \

		Provides: \
			accounts/group.fx-admins \

	EOF
	fixProject fx/accounts/group.fx-infra <<-'EOF'
		Name: group.fx-infra
		Requires: \
			accounts/user.fx-alpha \
			accounts/user.fx-bravo \

		Provides: \
			accounts/group.fx-infra \

	EOF
	fixProject fx/accounts/group.fx-devel <<-'EOF'
		Name: group.fx-devel
		Requires: \
			accounts/user.fx-charlie \

		Provides: \
			accounts/group.fx-devel \

	EOF
	# two key files, one of them holding two keys, two keys of one title; the login is the mail name
	fixProject fx/accounts/user.fx-alpha <<-'EOF'
		Name: user.fx-alpha
		Provides: \
			accounts/user.fx-alpha \
			install-user-fullname:Anna+Alpha \
			install-user-username:alpha \
			install-user-email:a.alpha@fx.test \
			install-user-ssh-key:keys/alpha/one.pub \
			install-user-ssh-key:keys/alpha/two \
			install-user-google-oauth2-id:1001 \

		Declares: \
			mdci-account:fullname:Anna+Alpha \
			mdci-account:username:alpha \
			mdci-account:email:a.alpha@fx.test \
			mdci-account:email-alias:anna@old.test \
			mdci-account:email-alias:a.alpha@other.test \
			mdci-account:ssh-key:keys/alpha/one.pub \
			mdci-account:ssh-key:keys/alpha/two \
			mdci-account:google-oauth2-id:1001 \

	EOF
	# the forge login differs from the mail name; two keys with no comment
	fixProject fx/accounts/user.fx-bravo <<-'EOF'
		Name: user.fx-bravo
		Provides: \
			accounts/user.fx-bravo \
			install-user-fullname:Boris+Van+Bravo \
			install-user-username:bbb \
			install-user-forge-login:bravo \
			install-user-email:b.bravo@fx.test \
			install-user-ssh-key:keys/bravo/key.pub \
			install-user-ssh-key:keys/bravo/spare.pub \
			install-user-google-oauth2-id:1002 \

	EOF
	# no key and no google id
	fixProject fx/accounts/user.fx-charlie <<-'EOF'
		Name: user.fx-charlie
		Provides: \
			accounts/user.fx-charlie \

		Declares: \
			mdci-account:fullname:Carl+Charlie \
			mdci-account:username:c.charlie \
			mdci-account:email:c.charlie@fx.test \
			mdci-account:attributes:--role:employee \

	EOF
	fixProject fx/accounts/user.fx-robot <<-'EOF'
		Name: user.fx-robot
		Provides: \
			accounts/user.fx-robot \
			install-user-fullname:Fx+Robot \
			install-user-username:fx-bot \
			install-user-email:fx-bot@fx.test \
			install-user-ssh-key:keys/robot/key.pub \

	EOF
	# reached only through client.deploy-fx
	fixProject fx/accounts/user.fx-outsider <<-'EOF'
		Name: user.fx-outsider
		Provides: \
			accounts/user.fx-outsider \
			install-user-fullname:Olga+Outsider \
			install-user-username:outsider \
			install-user-email:outsider@fx.test \

	EOF
	fixKey fx/accounts/user.fx-alpha/keys/alpha/one.pub 'ssh-ed25519 AAAAalpha1 alpha@one'
	fixKey fx/accounts/user.fx-alpha/keys/alpha/two 'ssh-ed25519 AAAAalpha2 alpha@two' 'ssh-rsa AAAAalpha3 alpha@one more words'
	fixKey fx/accounts/user.fx-bravo/keys/bravo/key.pub 'ssh-rsa AAAAbravo'
	fixKey fx/accounts/user.fx-bravo/keys/bravo/spare.pub 'ssh-rsa AAAAspare'
	fixKey fx/accounts/user.fx-robot/keys/robot/key.pub 'ssh-ed25519 AAAArobot robot@host'
}

# the index rows the way IndexNoCacheDistroOwned.include cuts them
fixRows(){
	local indexKey indexStart=2
	case "$1" in
		--index-requires) indexKey=REQ ; indexStart=1 ;;
		--index-provides) indexKey=PRV ;;
		--index-declares) indexKey=DCL ;;
		*) echo "unexpected index: $1" >&2 ; return 1 ;;
	esac
	( cd "$fixRoot/source" && find . -name project.inf | sed -e 's|^\./||' -e 's|/project.inf$||' | LC_ALL=C sort ) \
	| awk -v source="$fixRoot/source" -f "$indexProgram" \
	| awk -v indexKey="PRJ-$indexKey-" -v indexStart="$indexStart" '
		index($0, indexKey) == 1 {
			line = substr($0, 9) ; sub(/=/, " ", line) ; gsub(/\\:/, ":", line)
			partCount = split(line, parts)
			for (partNo = indexStart ; partNo <= partCount ; partNo++) print parts[1] " " parts[partNo]
		}
	'
}
# $1 index, then the command, as the system context runs it: cached, the command takes the index file
# last; with rigNoCache set, the rows come on stdin and echo answers /dev/stdin
DistroSystemContext(){
	local indexName="$1" ; shift
	echo "$indexName $1" >> "$fixRoot/index-reads"
	if [ -z "${rigNoCache:-}" ] ; then
		fixRows "$indexName" > "$fixRoot/index$indexName" && "$@" "$fixRoot/index$indexName"
	elif [ "$1" = echo ] ; then
		printf '%s' /dev/stdin
	else
		[ "$indexName" != "${rigFailIndex:-}" ] || { fixRows "$indexName" | "$@" ; return 1 ; }
		fixRows "$indexName" | "$@"
	fi
}

runBuilder(){
	( MDSC_SOURCE="$fixRoot/source" ; EXPORT_PATH="$fixRoot/export" ; . "$forgeBuilder" ) > "$fixRoot/builder.log" 2>&1
}

checkOk(){
	echo "ok   $1"
}
checkFail(){
	echo "FAIL $1"
	failCount=$(( failCount + 1 ))
}

outDir="$fixRoot/export/fx/instances/setup.instance-forge.fx.test"

fixBuild
mkdir -p "$fixRoot/expected"
cat > "$fixRoot/expected/users.csv" <<-'EOF'
	username,fullname,email,is_admin,google_oauth2_id
	a.alpha,Anna Alpha,a.alpha@fx.test,true,1001
	bravo,Boris Van Bravo,b.bravo@fx.test,false,1002
	c.charlie,Carl Charlie,c.charlie@fx.test,false,null
	fx-bot,Fx Robot,fx-bot@fx.test,false,null,readers
	outsider,Olga Outsider,outsider@fx.test,true,null
EOF
cat > "$fixRoot/expected/users.sshkeys.csv" <<-'EOF'
	username,key
	a.alpha,ssh-ed25519 AAAAalpha1 alpha@one:one.pub
	a.alpha,ssh-ed25519 AAAAalpha2 alpha@two
	a.alpha,ssh-rsa AAAAalpha3 alpha@one:two more words
	bravo,ssh-rsa AAAAbravo bravo:key.pub
	bravo,ssh-rsa AAAAspare bravo:spare.pub
	fx-bot,ssh-ed25519 AAAArobot robot@host
EOF
cat > "$fixRoot/expected/teams.members.csv" <<-'EOF'
	teamname,username
	acl-admins,a.alpha
	acl-developers,a.alpha
	acl-developers,bravo
	acl-developers,c.charlie
	maintainers,a.alpha
	maintainers,fx-bot
	maintainers,outsider
EOF

cat > "$fixRoot/expected/users.aliases.csv" <<-'EOF'
	username,email
	a.alpha,anna@old.test
	a.alpha,a.alpha@other.test
EOF

if runBuilder ; then checkOk "builder runs" ; else checkFail "builder runs" ; cat "$fixRoot/builder.log" ; fi
for csvName in users.csv users.sshkeys.csv users.aliases.csv teams.members.csv ; do
	if cmp -s "$fixRoot/expected/$csvName" "$outDir/$csvName" ; then
		checkOk "$csvName matches byte for byte"
	else
		checkFail "$csvName matches byte for byte"
		[ ! -f "$outDir/$csvName" ] || diff "$fixRoot/expected/$csvName" "$outDir/$csvName" || :
	fi
done
if [ -f "$outDir/users.csv.generated" ] ; then checkOk "the generated list is marked" ; else checkFail "the generated list is marked" ; fi

: > "$fixRoot/index-reads"
if runBuilder && ! grep -q ' cat$' "$fixRoot/index-reads" ; then checkOk "no index is copied through cat" ; else checkFail "no index is copied through cat" ; cat "$fixRoot/index-reads" ; fi

# two projects and no cache: each turn reads every index again
fixBuild
mkdir -p "$fixRoot/source/fx/instances/setup.instance-more.fx.test"
cp "$fixRoot/source/fx/instances/setup.instance-forge.fx.test/project.inf" "$fixRoot/source/fx/instances/setup.instance-more.fx.test/"
rigNoCache=1
if runBuilder ; then checkOk "builder runs with no cache" ; else checkFail "builder runs with no cache" ; cat "$fixRoot/builder.log" ; fi
rigNoCache=
for projectDir in "$outDir" "$fixRoot/export/fx/instances/setup.instance-more.fx.test" ; do
	for csvName in users.csv users.sshkeys.csv users.aliases.csv teams.members.csv ; do
		if cmp -s "$fixRoot/expected/$csvName" "$projectDir/$csvName" ; then
			checkOk "no cache, ${projectDir##*/}: $csvName matches byte for byte"
		else
			checkFail "no cache, ${projectDir##*/}: $csvName matches byte for byte"
		fi
	done
done

rigNoCache=1 rigFailIndex=--index-provides
if runBuilder ; then checkFail "with no cache a failed index stops the build" ; else checkOk "with no cache a failed index stops the build" ; fi
rigNoCache= rigFailIndex=

# each broken fixture must be refused, with the reason named and no CSV written
for checkRow in \
	"a missing key file|rm \"\$fixRoot/source/fx/accounts/user.fx-bravo/keys/bravo/key.pub\"|cannot read key file" \
	"a line that is no public key|fixKey fx/accounts/user.fx-bravo/keys/bravo/key.pub '-----BEGIN OPENSSH PRIVATE KEY-----'|not a public key" \
	"a user with no mail address|sed -i.bak '/install-user-email:b\\./d' \"\$fixRoot/source/fx/accounts/user.fx-bravo/project.inf\"|no mdci-account:email line" \
	"two line forms that differ|sed -i.bak 's/mdci-account:fullname:Anna+Alpha/mdci-account:fullname:Anna+Other/' \"\$fixRoot/source/fx/accounts/user.fx-alpha/project.inf\"|differ" \
	"a line missing from one of two forms|sed -i.bak '/mdci-account:google-oauth2-id:1001/d' \"\$fixRoot/source/fx/accounts/user.fx-alpha/project.inf\"|differ" \
	"a comma in a name|sed -i.bak 's/Boris+Van/Boris,Van/' \"\$fixRoot/source/fx/accounts/user.fx-bravo/project.inf\"|character" \
	"two users under one login|sed -i.bak 's/login:bravo/login:a.alpha/' \"\$fixRoot/source/fx/accounts/user.fx-bravo/project.inf\"|two accounts" \
	"two keys of one title in one file|fixKey fx/accounts/user.fx-bravo/keys/bravo/key.pub 'ssh-rsa AAAAbravo same' 'ssh-rsa AAAAother same'|two keys titled" \
	"a required account nobody provides|rm \"\$fixRoot/source/fx/accounts/user.fx-bravo/project.inf\"|no project provides" \
	"an alias that is another user's address|sed -i.bak 's/email-alias:anna@old.test/email-alias:b.bravo@fx.test/' \"\$fixRoot/source/fx/accounts/user.fx-alpha/project.inf\"|declared twice" \
; do
	checkName="${checkRow%%|*}"
	checkRest="${checkRow#*|}"
	fixBuild
	eval "${checkRest%|*}"
	if ! runBuilder && grep -q -- "${checkRest##*|}" "$fixRoot/builder.log" && [ ! -e "$outDir/users.csv" ] ; then
		checkOk "$checkName is refused"
	else
		checkFail "$checkName is refused"
	fi
done

# forgejo-seed over stand-ins: its host paths are moved into the fixture, curl records the users it sends
rigRoot="$fixRoot/rig"
mkdir -p "$rigRoot/bin" "$rigRoot/data" "$rigRoot/accounts"
sed "s|/usr/local/etc/forgejo|$rigRoot|g" "$machineRoot/data/os-commands/forgejo-seed" > "$rigRoot/forgejo-seed"
echo token > "$rigRoot/api-token"
cat > "$rigRoot/bin/curl" <<-'EOF'
	#!/bin/sh
	printf '%s\n' "$*" >> "$rigCalls"
	case "$*" in *'-X PATCH'*) printf 200 ;; *'-X PUT'*) printf 204 ;; *'-X POST'*) printf 201 ;; *'admin/users?limit=1'*) printf 200 ;; esac
EOF
printf '%s\n' '#!/bin/sh' 'echo 1' > "$rigRoot/bin/su"
printf '%s\n' '#!/bin/sh' 'echo 7' > "$rigRoot/bin/jq"
printf '%s\n' '#!/bin/sh' 'echo secret' > "$rigRoot/bin/forgejo"
chmod 755 "$rigRoot/bin/"*
printf '%s\n' 'username,fullname,email,is_admin,google_oauth2_id' 'seed.one,Seed One,one@fx.test,false,null,readers' > "$rigRoot/data/users.csv"
printf '%s\n' 'username,key' 'seed.one,ssh-rsa AAAAseed seed' > "$rigRoot/data/users.sshkeys.csv"
printf '%s\n' 'username,fullname,email,is_admin,google_oauth2_id' 'hostone,Host One,hostone@fx.test,true,null' > "$rigRoot/accounts/users.csv"
printf '%s\n' 'username,key' 'hostone,ssh-rsa AAAAhost host' > "$rigRoot/accounts/users.sshkeys.csv"

# prints the logins created, the logins keys went to, and the login_name of the first one
runSeed(){
	: > "$rigRoot/calls"
	if ! PATH="$rigRoot/bin:$PATH" rigCalls="$rigRoot/calls" DATA_PATH="$rigRoot/data" sh "$rigRoot/forgejo-seed" > "$rigRoot/seed.log" 2>&1 ; then
		echo failed ; return 0
	fi
	echo "users:$( sed -n 's/.*-X POST [^ ]*\/admin\/users -H.*"username":"\([^"]*\)".*/ \1/p' "$rigRoot/calls" | tr -d '\n' )" \
		"keys:$( sed -n 's/.*-X POST [^ ]*\/admin\/users\/\([^\/ ]*\)\/keys .*/ \1/p' "$rigRoot/calls" | tr -d '\n' )" \
		"login_name:$( sed -n 's/.*"username":"seed\.one".*"login_name":"\([^"]*\)".*/\1/p' "$rigRoot/calls" )"
}
checkSeed(){
	if [ "$2" = "$3" ] ; then checkOk "$1" ; else checkFail "$1" ; echo "     got:    $2" ; echo "     wanted: $3" ; fi
}

checkSeed "with a hand-written list the host accounts are merged as before" \
	"$( runSeed )" "users: seed.one hostone keys: seed.one hostone login_name:null"
: > "$rigRoot/data/users.csv.generated"
checkSeed "with a generated list the host accounts are left out" \
	"$( runSeed )" "users: seed.one keys: seed.one login_name:null"


printf '%s\n' 'username,email' 'seed.one,held@fx.test' 'seed.one,further@fx.test' > "$rigRoot/data/users.aliases.csv"
cat > "$rigRoot/bin/curl" <<-'EOF_CURL'
	#!/bin/sh
	printf '%s\n' "$*" >> "$rigCalls"
	case "$*" in *'-X PATCH'*) printf 200 ;; *'-X PUT'*) printf 204 ;; *'-X POST'*) printf 201 ;; *'admin/users?limit=1'*) printf 200 ;; *'/user/emails'*) printf '[{"email":"held@fx.test"}]' ;; esac
EOF_CURL
runSeed > /dev/null
checkSeed "an alias is added as its user, and a held one is left" \
	"$( sed -n 's/.*-X POST [^ ]*\/user\/emails .*-H Sudo: \([^ ]*\) .*"emails":\["\([^"]*\)".*/\1 \2/p' "$rigRoot/calls" )" "seed.one further@fx.test"
[ "$failCount" -eq 0 ] || { echo "$failCount check(s) failed" ; exit 1 ; }
echo "all checks passed"
