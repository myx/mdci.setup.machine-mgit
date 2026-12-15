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

echo "$failCount failed"
[ "$failCount" = 0 ]
