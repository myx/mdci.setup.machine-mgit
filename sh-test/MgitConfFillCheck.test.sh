#!/usr/bin/env bash
#
# The role ships the common app.ini and rst.env with @MGIT_*@ placeholders, and
# common-mgit.fill-conf.txt fills them in the staged conf folder from the
# instance's variables. With a needed variable missing, the live conf is staged
# instead, so no placeholder reaches a running forge. An instance's own file,
# which holds no placeholder, is left as it is.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
checkRoot="$( mktemp -d "$machineRoot/sh-test/MgitConfFillCheck.XXXXXX" )"
trap 'rm -rf -- "$checkRoot"' EXIT
mkdir "$checkRoot/live" "$checkRoot/staged"
[ ! -f "$machineRoot/host/install/common-mgit.fill-conf.txt" ] || sed "s|/usr/local/etc/forgejo/conf/|$checkRoot/live/|g" "$machineRoot/host/install/common-mgit.fill-conf.txt" > "$checkRoot/fill"
failCount=0

check() {
	if eval "$2" ; then
		echo "ok   $1"
	else
		echo "FAIL $1"
		failCount=$(( failCount + 1 ))
	fi
}

stageShipped() {
	rm -f "$checkRoot/staged"/*
	cp "$machineRoot/data/forgejo-conf/app.ini" "$machineRoot/data/forgejo-conf/rst.env" "$checkRoot/staged/" 2>/dev/null || :
}

runFill() {
	( cd "$checkRoot/staged" && env -i PATH="$PATH" "$@" sh -e ../fill > ../fill.out 2>&1 )
}

stageShipped
check "a forge with its own names and ports is filled" 'runFill MGIT_ORG=mdv MGIT_DOMAIN=mgit.example.test MGIT_SSH_DOMAIN=host.example.test MGIT_HTTP_PORT=22080 MGIT_SSH_LISTEN_PORT=23222 MGIT_SSH_PORT=32222 MGIT_ADMIN_USER=dev-bot'
for wantLine in "APP_NAME = Mgit mdv" "DOMAIN = mgit.example.test" "SSH_DOMAIN = host.example.test" "ROOT_URL = https://mgit.example.test/" "HTTP_PORT = 22080" "SSH_LISTEN_PORT = 23222" "SSH_PORT = 32222" ; do
	check "app.ini holds: $wantLine" 'grep -q -x -F "$wantLine" "$checkRoot/staged/app.ini"'
done
for wantLine in "FORGEJO_URL=mgit.example.test" "FORGEJO_ADMIN_USER=dev-bot" "FORGEJO_USER=dev-bot" "FORGEJO_API=http://127.0.0.1:22080/api/v1" ; do
	check "rst.env holds: $wantLine" 'grep -q -x -F "$wantLine" "$checkRoot/staged/rst.env"'
done
check "no placeholder and no backup is left to be synced" '! grep -q "@MGIT_" "$checkRoot/staged"/* && [ "$( ls -A "$checkRoot/staged" | wc -l )" -eq 2 ]'

stageShipped
check "the optional variables have defaults" 'runFill MGIT_ORG=mel MGIT_DOMAIN=mgit.example.test MGIT_HTTP_PORT=25080 MGIT_SSH_LISTEN_PORT=25222'
for wantLine in "APP_NAME = Mgit mel" "SSH_DOMAIN = mgit.example.test" "SSH_PORT = 25222" ; do
	check "by default app.ini holds: $wantLine" 'grep -q -x -F "$wantLine" "$checkRoot/staged/app.ini"'
done
check "by default the acting user is mdci-bot" 'grep -q -x -F "FORGEJO_USER=mdci-bot" "$checkRoot/staged/rst.env"'

stageShipped
printf '%s\n' 'live-ini' > "$checkRoot/live/app.ini" ; printf '%s\n' 'live-env' > "$checkRoot/live/rst.env"
check "a missing port ends non-zero" '! runFill MGIT_ORG=mel MGIT_DOMAIN=mgit.example.test MGIT_HTTP_PORT=25080'
check "and the live conf is staged, so nothing changes on the forge" '[ "$( cat "$checkRoot/staged/app.ini" "$checkRoot/staged/rst.env" | tr "\n" " " )" = "live-ini live-env " ]'

rm -f "$checkRoot/staged"/* ; printf '%s\n' 'DOMAIN = own' > "$checkRoot/staged/app.ini" ; printf '%s\n' 'FORGEJO_URL=own' > "$checkRoot/staged/rst.env"
check "an instance’s own conf needs no variable" 'runFill'
check "and is left as it is" '[ "$( cat "$checkRoot/staged/app.ini" "$checkRoot/staged/rst.env" | tr "\n" " " )" = "DOMAIN = own FORGEJO_URL=own " ]'

check "the role runs it on the staged conf, before the sync" 'grep -q -F "image-install:deploy-patch-script-prefix:.:host/install/common-mgit.fill-conf.txt:forgejo-conf" "$machineRoot/project.inf"'

echo "$failCount failed"
[ "$failCount" = 0 ]
