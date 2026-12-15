#!/usr/bin/env bash
## The machine package setup.machine-mgit in the myx namespace, read against the tree it is meant to stand in:
## one assertion per statement of the item that names it, plus three rows keeping the rest of the workspace still.
## The tree is argument 1 or $MMDAPP: a workspace root holding source/. The project index is read from that tree in
## source mode, so a run measures the tree it was given and never a cache. Nothing reaches a host, and nothing
## outside the given tree is written.
##
##   bash MgitMachinePackageCheck.test.sh <workspace root>
##
set -u
: "${MDLT_ORIGIN:?⛔ ERROR: MgitMachinePackageCheck: MDLT_ORIGIN is not set}"

rigRoot="${1:-${MMDAPP:-}}"
[ -n "$rigRoot" ] || { echo "⛔ ERROR: MgitMachinePackageCheck: no tree given, and MMDAPP is not set" >&2 ; exit 1 ; }
[ -d "$rigRoot/source" ] || { echo "⛔ ERROR: MgitMachinePackageCheck: no source/ under $rigRoot" >&2 ; exit 1 ; }
rigTool="$MDLT_ORIGIN/myx/myx.distro-system/sh-scripts/ListDistroProjects.fn.sh"
[ -f "$rigTool" ] || { echo "⛔ ERROR: MgitMachinePackageCheck: the project index tool is not at $rigTool -- refusing to report a result" >&2 ; exit 1 ; }

rigPrj="$rigRoot/source/myx/mdci-packages-myx/setup.machine-mgit"
rigMel="$rigRoot/source/mel/mdci-packages-mel/setup.feature-mgit"
rigGuest="$rigRoot/source/mel/mdci-instances-mel/setup.instance-mgit.meloscope.nz"
## Five rows keep mel's two projects still, and six compare this body with mel's. A tree without mel cannot
## answer them, so it refuses rather than reporting a result about a subject it never read.
[ -f "$rigMel/project.inf" ] || { echo "⛔ ERROR: MgitMachinePackageCheck: no mel Forgejo package under $rigRoot -- refusing to report a result" >&2 ; exit 1 ; }
[ -f "$rigGuest/project.inf" ] || { echo "⛔ ERROR: MgitMachinePackageCheck: no mel mgit guest under $rigRoot -- refusing to report a result" >&2 ; exit 1 ; }

rigPassCount=0
rigFailCount=0
rigAssert(){ ## what is asserted, got, want
	if [ "$2" = "$3" ] ; then
		printf '  PASS  %s\n' "$1" ; rigPassCount=$(( rigPassCount + 1 ))
	else
		printf '  FAIL  %s\n        got:  %s\n        want: %s\n' "$1" "$2" "$3" ; rigFailCount=$(( rigFailCount + 1 ))
	fi
}
rigQuery(){ ## provides value -> the projects that tree resolves it to, one a line
	MMDAPP="$rigRoot" "$rigTool" --distro-from-source --provides "$1" 2> /dev/null \
		| LC_ALL=C grep -v -e '^SystemContext' -e '^|' -e '^$'
}
rigInf(){ ## field -> that field's values in the package project.inf, in order, space-joined
	LC_ALL=C awk -v want="$1:" '
		{ line = $0 ; sub(/[[:space:]]+$/, "", line) }
		line ~ ("^" want) { inField = 1 ; sub(/^[^:]*:[[:space:]]*/, "", line) ; sub(/[[:space:]]*\\$/, "", line) ; if (line != "") acc = acc " " line ; next }
		inField && line ~ /^[[:space:]]/ { item = line ; sub(/^[[:space:]]+/, "", item) ; sub(/[[:space:]]*\\$/, "", item) ; if (item != "") acc = acc " " item ; next }
		/^[A-Za-z]/ { inField = 0 }
		END { sub(/^ /, "", acc) ; print acc }
	' "$rigPrj/project.inf" 2> /dev/null
}
rigHas(){ ## word, haystack -> yes or no
	case " $2 " in *" $1 "*) echo yes ;; *) echo no ;; esac
}

echo "-- the project stands where the item names it, under its own name --"
rigAssert "project.inf stands at myx/mdci-packages-myx/setup.machine-mgit" "$( [ -f "$rigPrj/project.inf" ] && echo yes || echo no )" "yes"
rigAssert "its Name is setup.machine-mgit" "$( rigInf Name )" "setup.machine-mgit"

echo "-- what it declares --"
rigProvides="$( rigInf Provides )"
rigAssert "it provides standard/setup.machine-mgit" "$( rigHas standard/setup.machine-mgit "$rigProvides" )" "yes"
rigAssert "it provides no cloud.all/setup.feature-mgit, a name mel keeps its own provider of" "$( rigHas cloud.all/setup.feature-mgit "$rigProvides" )" "no"
rigAssert "it requires the FreeBSD floor and the myx.common feature" \
	"$( printf '%s\n' "$( rigInf Requires )" | tr ' ' '\n' | LC_ALL=C grep -c -e '^standard/setup\.machine-freebsd$' -e '^standard/setup\.feature-myx\.common$' )" 2
rigAssert "it defines FREEBSD_PKG_LATEST as YES, the latest-branch switch its body was written for" "$( rigHas image-install:context-variable:FREEBSD_PKG_LATEST:define:YES "$rigProvides" )" "yes"
rigAssert "it declares the forgejo-conf pair, collected across the sequence" \
	"$( rigHas image-prepare:sync-source-files:**:data/forgejo-conf:forgejo-conf "$rigProvides" ) $( rigHas image-install:deploy-sync-files:forgejo-conf:/usr/local/etc/forgejo/conf "$rigProvides" )" "yes yes"
rigAssert "it declares the forgejo-data pair, collected across the sequence" \
	"$( rigHas image-prepare:sync-source-files:**:data/forgejo-data:forgejo-data "$rigProvides" ) $( rigHas image-install:deploy-sync-files:forgejo-data:/usr/local/etc/forgejo/data "$rigProvides" )" "yes yes"

echo "-- the body it carries --"
rigAssert "the install fragment is declared before the restart, in that order" \
	"$( printf '%s\n' "$rigProvides" | tr ' ' '\n' | LC_ALL=C awk '
		/exec-update-before:host\/install\/common-mgit\.install\.txt/ { before = NR ; }
		/exec-update-after:host\/install\/common-mgit\.restart\.txt/ { after = NR ; }
		END { print ( before != "" && after != "" && before < after ) ? "before-then-after" : "out-of-order" ; }' )" "before-then-after"
rigAssert "both fragments stand" "$( LC_ALL=C ls "$rigPrj/host/install" 2> /dev/null | LC_ALL=C sort | tr '\n' ' ' )" "common-mgit.install.txt common-mgit.restart.txt "
rigAssert "the install fragment installs Forgejo from the package set" \
	"$( LC_ALL=C grep -c 'pkg install -y git www/forgejo-lts' "$rigPrj/host/install/common-mgit.install.txt" 2> /dev/null )" 1
rigAssert "the three os-commands stand, each executable" \
	"$( LC_ALL=C ls -l "$rigPrj/data/os-commands" 2> /dev/null | LC_ALL=C awk '$1 ~ /^-rwx/ { print $NF ; }' | LC_ALL=C sort | tr '\n' ' ' )" \
	"forgejo-rst forgejo-rst-setup forgejo-rst.sh "
rigAssert "every shell file of the body parses under /bin/sh and under dash" \
	"$( for rigF in "$rigPrj/host/install/common-mgit.install.txt" "$rigPrj/host/install/common-mgit.restart.txt" "$rigPrj/data/os-commands/forgejo-rst" "$rigPrj/data/os-commands/forgejo-rst-setup" "$rigPrj/data/os-commands/forgejo-rst.sh" ; do
		/bin/sh -n "$rigF" 2> /dev/null && /bin/dash -n "$rigF" 2> /dev/null && echo ok || echo "bad:${rigF##*/}" ; done | LC_ALL=C sort -u | tr '\n' ' ' )" "ok "

echo "-- the index resolves the name to it, and the alias to mel --"
rigAssert "the index resolves standard/setup.machine-mgit to this project" \
	"$( rigQuery standard/setup.machine-mgit | tr '\n' ' ' )" "myx/mdci-packages-myx/setup.machine-mgit "
rigAssert "control, the same query with another name resolves to mel's package alone" \
	"$( rigQuery cloud.all/setup.feature-mgit | tr '\n' ' ' )" "mel/mdci-packages-mel/setup.feature-mgit "

echo "-- and nothing else moved --"
rigAssert "mel's Forgejo package still provides the alias" \
	"$( LC_ALL=C grep -c 'cloud.all/setup.feature-mgit' "$rigMel/project.inf" 2> /dev/null )" 1
rigAssert "the mgit guest keeps its own install fragment" \
	"$( [ -f "$rigGuest/host/install/install-mgit.sh.txt" ] && echo yes || echo no )" "yes"
rigAssert "the mgit guest keeps its own deploy target" \
	"$( LC_ALL=C grep -c 'deploy-ssh-client-settings:--ssh-name:mgit.meloscope.nz:--ssh-host:bhv1h1.myx.co.nz:--ssh-port:25022' "$rigGuest/project.inf" 2> /dev/null )" 1
rigSame="yes"
for rigF in host/install/common-mgit.install.txt host/install/common-mgit.restart.txt data/os-commands/forgejo-rst data/os-commands/forgejo-rst-setup data/os-commands/forgejo-rst.sh SETUP.md ; do
	cmp -s "$rigMel/$rigF" "$rigPrj/$rigF" || rigSame="$rigSame $rigF"
done
rigAssert "the body here is mel's body, byte for byte" "$rigSame" "yes"

if [ "$rigFailCount" -ne 0 ] ; then
	echo "⛔ MGIT MACHINE PACKAGE CHECK FAILED: $rigFailCount of $(( rigPassCount + rigFailCount )) assertion(s) against $rigRoot" >&2 ; exit 1
fi
printf 'MGIT_MACHINE_PACKAGE: OK (%d assertions against %s)\n' "$rigPassCount" "$rigRoot"
