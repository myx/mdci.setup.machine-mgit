#!/usr/bin/env bash
#
# mgit-repo-key makes a public key a read-write deploy key of a repository, whatever stands there already:
# a key held read-only is replaced, since the forge has no call that changes one, and a key held read-write
# is left as it is, under any title. The command runs here over stand-ins: no forge and no host is reached.

set -eu

machineRoot="$( cd "$( dirname "$0" )/.." && pwd )"
keyCommand="$machineRoot/data/os-commands/mgit-repo-key"
checkRoot="$( mktemp -d "$machineRoot/sh-test/MgitRepoKeyReplaceCheck.XXXXXX" )"
trap 'rm -rf -- "$checkRoot"' EXIT
failCount=0

# The stand-ins: the token file is read with cat, and every forge call goes through curl.
# curl records its words. A call that asks for the status answers 204 to a delete and 201 to a post,
# a call for the repositories of an organisation answers its first page, its second, and then none,
# and any other plain call answers the key list of the case.
mkdir -p "$checkRoot/bin"
printf '%s\n' '#!/bin/sh' 'echo rig-token' > "$checkRoot/bin/cat"
cat > "$checkRoot/bin/curl" <<'STUB'
#!/bin/sh
echo "curl $*" >> "$CHECK_LOG"
case " $* " in
	*" -X DELETE "*) printf '204' ;;
	*" -X POST "*) printf '201' ;;
	*/orgs/*"page=1 ") /bin/cat "$CHECK_REPOS_ONE" ;;
	*/orgs/*"page=2 ") /bin/cat "$CHECK_REPOS_TWO" ;;
	*/orgs/*) printf '[]' ;;
	*) /bin/cat "$CHECK_KEYS" ;;
esac
STUB
chmod 755 "$checkRoot/bin/cat" "$checkRoot/bin/curl"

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

printf '%s' '[{"name":"one"},{"name":"two"}]' > "$checkRoot/repos-one"
printf '%s' '[{"name":"three"}]' > "$checkRoot/repos-two"

# $1 the case name, $2 the key list the forge answers, $3 the repository word, rig/one where left out
checkRun() {
	checkCase="$1" ; printf '%s' "$2" > "$checkRoot/$1.keys" ; : > "$checkRoot/$1.log"
	checkRc=0
	env PATH="$checkRoot/bin:$PATH" CHECK_LOG="$checkRoot/$1.log" CHECK_KEYS="$checkRoot/$1.keys" FORGEJO_API=http://forge.test/api/v1 \
		CHECK_REPOS_ONE="$checkRoot/repos-one" CHECK_REPOS_TWO="$checkRoot/repos-two" \
		keyTitle='rig key' keyLine='ssh-ed25519 AAAArig rig@box' \
		"$checkShell" "$keyCommand" "${3:-rig/one}" > "$checkRoot/$1.out" 2> "$checkRoot/$1.err" || checkRc=$?
}
checkCount() { grep -c -e "$2" "$checkRoot/$1" || : ; }

for checkShell in sh dash ; do
	command -v "$checkShell" > /dev/null 2>&1 || { echo "skip [$checkShell] is not on this machine" ; continue ; }

	checkRun "$checkShell-readonly" '[{"id":7,"title":"old title","key":"ssh-ed25519 AAAArig other@comment","read_only":true},{"id":8,"title":"someone","key":"ssh-ed25519 AAAAelse x","read_only":true}]'
	checkAssert "[$checkShell] the key held read-only: its entry is deleted by its id, then the key is posted read-write" \
		"$checkRc $( checkCount "$checkShell-readonly.log" ' -X DELETE .*/repos/rig/one/keys/7$' ) $( checkCount "$checkShell-readonly.log" ' -X DELETE ' ) $( checkCount "$checkShell-readonly.log" ' -X POST .*"read_only":false' )" "0 1 1 1"
	checkAssert "[$checkShell] the key held read-only: the delete comes before the post, and it says replaced" \
		"$( awk '/ -X DELETE / { seenDelete = NR ; } / -X POST / { print ( seenDelete && seenDelete < NR ) ? "before" : "not before" ; exit ; }' "$checkRoot/$checkShell-readonly.log" ) $( checkCount "$checkShell-readonly.out" '^mgit-repo-key: replaced rig/one$' )" "before 1"

	checkRun "$checkShell-readwrite" '[{"id":7,"title":"old title","key":"ssh-ed25519 AAAArig other@comment","read_only":false}]'
	checkAssert "[$checkShell] the key held read-write under another title: nothing is deleted or posted, and it says exists" \
		"$checkRc $( checkCount "$checkShell-readwrite.log" ' -X ' ) $( checkCount "$checkShell-readwrite.out" '^mgit-repo-key: exists rig/one$' )" "0 0 1"

	checkRun "$checkShell-absent" '[{"id":8,"title":"someone","key":"ssh-ed25519 AAAAelse x","read_only":true}]'
	checkAssert "[$checkShell] the key not held: it is posted read-write, nothing is deleted, and it says added" \
		"$checkRc $( checkCount "$checkShell-absent.log" ' -X DELETE ' ) $( checkCount "$checkShell-absent.log" ' -X POST .*"read_only":false' ) $( checkCount "$checkShell-absent.out" '^mgit-repo-key: added rig/one$' )" "0 0 1 1"

	checkRun "$checkShell-title" '[{"id":9,"title":"rig key","key":"ssh-ed25519 AAAAelse x","read_only":true}]'
	checkAssert "[$checkShell] the title held by another key: left as it is, as before" \
		"$checkRc $( checkCount "$checkShell-title.log" ' -X ' ) $( checkCount "$checkShell-title.out" '^mgit-repo-key: exists rig/one$' )" "0 0 1"

	checkRun "$checkShell-pages" '[]' 'rig/*'
	checkAssert "[$checkShell] a whole organisation: the repositories of every page get the key, not of the first page alone" \
		"$checkRc $( checkCount "$checkShell-pages.out" '^mgit-repo-key: added rig/one$' ) $( checkCount "$checkShell-pages.out" '^mgit-repo-key: added rig/two$' ) $( checkCount "$checkShell-pages.out" '^mgit-repo-key: added rig/three$' ) $( checkCount "$checkShell-pages.log" ' -X POST ' )" "0 1 1 1 3"
done

[ "$failCount" -eq 0 ] || { echo "$failCount check(s) failed" ; exit 1 ; }
echo "all checks passed"
