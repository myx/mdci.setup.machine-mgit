#!/usr/bin/env bash
#
# The restart fragment runs after the conf sync. Forgejo runs as 'git' and
# writes its generated secrets into app.ini, so the synced conf folder is
# owned by git before the service restarts, and a TBD INTERNAL_TOKEN, which
# Forgejo does not generate, is replaced by a generated secret.

set -eu

fragmentFile="$( cd "$( dirname "$0" )/.." && pwd )/host/install/common-mgit.restart.txt"
chownPattern='^chown -R git:git /usr/local/etc/forgejo/conf$'
failCount=0

[ -f "$fragmentFile" ] || { echo "FAIL restart fragment exists" ; exit 1 ; }
echo "ok   restart fragment exists"

chownLine="$( grep -n -E "$chownPattern" "$fragmentFile" | head -1 | cut -d: -f1 )"
restartLine="$( grep -n 'service forgejo restart' "$fragmentFile" | head -1 | cut -d: -f1 )"
tokenLine="$( grep -n 'forgejo generate secret INTERNAL_TOKEN' "$fragmentFile" | head -1 | cut -d: -f1 )"

if [ -n "$chownLine" ] ; then
	echo "ok   conf folder is chowned to git"
else
	echo "FAIL conf folder is chowned to git"
	failCount=$(( failCount + 1 ))
fi

if [ -n "$chownLine" ] && [ -n "$restartLine" ] && [ "$chownLine" -lt "$restartLine" ] ; then
	echo "ok   chown comes before the restart"
else
	echo "FAIL chown comes before the restart"
	failCount=$(( failCount + 1 ))
fi

if [ -n "$tokenLine" ] && grep -q -E 'INTERNAL_TOKEN.*TBD' "$fragmentFile" ; then
	echo "ok   a TBD INTERNAL_TOKEN is replaced by a generated secret"
else
	echo "FAIL a TBD INTERNAL_TOKEN is replaced by a generated secret"
	failCount=$(( failCount + 1 ))
fi

if [ -n "$tokenLine" ] && [ -n "$restartLine" ] && [ "$tokenLine" -lt "$restartLine" ] ; then
	echo "ok   the secret is generated before the restart"
else
	echo "FAIL the secret is generated before the restart"
	failCount=$(( failCount + 1 ))
fi

check() {
	if eval "$2" ; then
		echo "ok   $1"
	else
		echo "FAIL $1"
		failCount=$(( failCount + 1 ))
	fi
}

check "a missing Google client setting is reported and the deploy goes on" 'grep -q "WARNING: MGIT_OAUTH_CLIENT_ID or MGIT_OAUTH_CLIENT_SECRET is not set" "$fragmentFile"'
check "a TBD placeholder client id counts as missing" 'grep -q "MGIT_OAUTH_CLIENT_ID}\" = \"TBD\"" "$fragmentFile"'
check "a TBD placeholder client secret counts as missing" 'grep -q "MGIT_OAUTH_CLIENT_SECRET}\" = \"TBD\"" "$fragmentFile"'
check "no missing sign-in setting stops the deploy" '! grep -q "must be set" "$fragmentFile" && ! grep -q "exit 1" "$fragmentFile"'
check "missing settings fall back to TBD values" 'grep -q "MGIT_OAUTH_CLIENT_ID=\"\${MGIT_OAUTH_CLIENT_ID:-TBD}\"" "$fragmentFile" && grep -q "MGIT_OAUTH_CLIENT_SECRET=\"\${MGIT_OAUTH_CLIENT_SECRET:-TBD}\"" "$fragmentFile"'
check "the Google source is created as OpenID Connect" 'grep -q "forgejo admin auth add-oauth --name Google --provider openidConnect" "$fragmentFile"'
check "the Google source uses Google's discovery URL" 'grep -q "auto-discover-url https://accounts.google.com/.well-known/openid-configuration" "$fragmentFile"'
check "no source uses the google provider type that Forgejo rejects" '! grep -q "provider google" "$fragmentFile"'
check "the Google source is updated when it exists" 'grep -q "forgejo admin auth update-oauth --id" "$fragmentFile"'
check "the existing source is found by its name" 'grep -q "forgejo admin auth list" "$fragmentFile"'
check "the secret is a variable reference, never a literal" 'grep -q "MGIT_OAUTH_CLIENT_SECRET" "$fragmentFile" && ! grep -q -E "secret .[A-Za-z0-9_-]{20,}" "$fragmentFile"'
check "the settings are read before any change" '[ "$( grep -n "^MGIT_OAUTH_CLIENT_ID=" "$fragmentFile" | head -1 | cut -d: -f1 )" -lt "$( grep -n "^sysrc forgejo_enable" "$fragmentFile" | head -1 | cut -d: -f1 )" ]'
check "the source is set up after the restart" '[ "$( grep -n "forgejo admin auth add-oauth" "$fragmentFile" | head -1 | cut -d: -f1 )" -gt "$( grep -n "service forgejo restart" "$fragmentFile" | head -1 | cut -d: -f1 )" ]'
check "a first start is waited for before the source is read" '[ "$( grep -n "seq 60" "$fragmentFile" | head -1 | cut -d: -f1 )" -lt "$( grep -n "^googleSourceId=" "$fragmentFile" | head -1 | cut -d: -f1 )" ]'
check "the seed takes its token from the command that has --raw" '! grep "admin user create" "${fragmentFile%/host/*}/data/os-commands/forgejo-seed" | grep -q -- "--raw" && grep -q "admin user generate-access-token .*--raw" "${fragmentFile%/host/*}/data/os-commands/forgejo-seed"'
check "the fragment parses under sh" 'sh -n "$fragmentFile"'

machineRoot="${fragmentFile%/host/*}"
keepScript="$machineRoot/host/install/common-mgit.keep-secrets.txt"
checkRoot="$( mktemp -d "$machineRoot/sh-test/MgitConfOwnershipCheck.XXXXXX" )"
trap 'rm -rf -- "$checkRoot"' EXIT
printf '%s\n' '[server]' 'LFS_JWT_SECRET   = live-lfs_1' '[security]' 'INTERNAL_TOKEN = live.token.2' 'SECRET_KEY = live-key' '[oauth2]' 'JWT_SECRET = TBD' > "$checkRoot/live.ini"
printf '%s\n' '[server]' 'LFS_JWT_SECRET = TBD' '[security]' 'INTERNAL_TOKEN = TBD' 'SECRET_KEY = shipped-key' '[oauth2]' 'JWT_SECRET = TBD' > "$checkRoot/app.ini"
[ ! -f "$keepScript" ] || sed "s|/usr/local/etc/forgejo/conf/app.ini|$checkRoot/live.ini|g" "$keepScript" > "$checkRoot/keep"
[ ! -f "$checkRoot/keep" ] || ( cd "$checkRoot" && sh -e ./keep > keep.out 2>&1 ) || :
check "the staged conf takes the live secrets in place of placeholders, and nothing else" '[ "$( tr "\n" "|" < "$checkRoot/app.ini" )" = "[server]|LFS_JWT_SECRET = live-lfs_1|[security]|INTERNAL_TOKEN = live.token.2|SECRET_KEY = shipped-key|[oauth2]|JWT_SECRET = TBD|" ]'
check "no secret is printed" '[ -f "$checkRoot/keep.out" ] && ! grep -q live "$checkRoot/keep.out"'
check "no backup of the conf is left to be synced" '[ -f "$checkRoot/keep" ] && [ ! -f "$checkRoot/app.ini.keep" ]'
printf '%s\n' 'JWT_SECRET = TBD' > "$checkRoot/app.ini" ; rm -f "$checkRoot/live.ini"
[ ! -f "$checkRoot/keep" ] || ( cd "$checkRoot" && sh -e ./keep > keep.out 2>&1 ) || echo "exit $?" >> "$checkRoot/keep.out"
check "a first install, with no live conf, is left as shipped" '[ -f "$checkRoot/keep" ] && [ "$( cat "$checkRoot/app.ini" )" = "JWT_SECRET = TBD" ] && ! grep -q "^exit" "$checkRoot/keep.out"'
printf '%s\n' 'JWT_SECRET = live-jwt' > "$checkRoot/live.ini" ; rm -f "$checkRoot/app.ini" ; mkdir "$checkRoot/app.ini"
check "a staged conf that cannot be rewritten ends non-zero" '[ -f "$checkRoot/keep" ] && ! ( cd "$checkRoot" && sh ./keep > /dev/null 2>&1 )'
rmdir "$checkRoot/app.ini" ; printf '%s\n' 'JWT_SECRET = a|b&c\d' > "$checkRoot/live.ini" ; printf '%s\n' 'JWT_SECRET = TBD' > "$checkRoot/app.ini"
[ ! -f "$checkRoot/keep" ] || ( cd "$checkRoot" && sh ./keep > /dev/null 2>&1 ) || :
check "a live value holding sed characters is carried as it is" '[ "$( cat "$checkRoot/app.ini" )" = "JWT_SECRET = a|b&c\\d" ]'
printf '%s\n' 'JWT_SECRET = live-jwt' > "$checkRoot/live.ini" ; printf '%s \n' 'JWT_SECRET = TBD' > "$checkRoot/app.ini"
[ ! -f "$checkRoot/keep" ] || ( cd "$checkRoot" && sh ./keep > /dev/null 2>&1 ) || :
check "a placeholder line with trailing space takes the live value too" '[ "$( cat "$checkRoot/app.ini" )" = "JWT_SECRET = live-jwt" ]'
mkdir "$checkRoot/bin" ; printf '%s\n' '#!/bin/sh' 'case "$1" in (-i.keep) : > app.ini.keep ; exit 1 ;; esac' 'PATH=/usr/bin:/bin exec sed "$@"' > "$checkRoot/bin/sed" ; chmod 755 "$checkRoot/bin/sed"
[ ! -f "$checkRoot/keep" ] || ( cd "$checkRoot" && PATH="$checkRoot/bin:$PATH" sh ./keep > /dev/null 2>&1 ) || :
check "a failed rewrite leaves no backup to be synced either" '[ -f "$checkRoot/keep" ] && [ ! -f "$checkRoot/app.ini.keep" ]'
check "the role runs it on the staged conf, before the sync" 'grep -q -F "image-install:deploy-patch-script-prefix:.:host/install/common-mgit.keep-secrets.txt:forgejo-conf" "$machineRoot/project.inf"'

echo "$failCount failed"
[ "$failCount" = 0 ]
