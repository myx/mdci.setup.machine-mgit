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

echo "$failCount failed"
[ "$failCount" = 0 ]
