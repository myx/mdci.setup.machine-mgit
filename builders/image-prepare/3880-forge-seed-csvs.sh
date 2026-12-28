#!/usr/bin/env bash
# ^^^ for syntax checking in the editor only

# For each project declaring image-prepare:forge-seed-csvs, writes the forge seed CSVs into its
# export folder. The runner sources this file inside an `if`, so every failure returns by itself.

forgeProjects="$( DistroSystemContext --index-declares awk '($2 == "image-prepare:forge-seed-csvs" || index($2, "image-prepare:forge-seed-csvs:") == 1) && !seen[$1]++ { print $1 ; }' )" || return 1

if [ -n "$forgeProjects" ] ; then
	forgeRequiresPath="$( DistroSystemContext --index-requires echo )" || return 1
	forgeProvidesPath="$( DistroSystemContext --index-provides echo )" || return 1
	forgeDeclaresPath="$( DistroSystemContext --index-declares echo )" || return 1
	# with no cache the rows are read once, here, where a failed index still stops the build
	[ "$forgeRequiresPath" != "/dev/stdin" ] || forgeRequiresText="$( DistroSystemContext --index-requires cat )" || return 1
	[ "$forgeProvidesPath" != "/dev/stdin" ] || forgeProvidesText="$( DistroSystemContext --index-provides cat )" || return 1
	[ "$forgeDeclaresPath" != "/dev/stdin" ] || forgeDeclaresText="$( DistroSystemContext --index-declares cat )" || return 1

	while IFS= read -r forgeProject ; do
		echo "forge-seed-csvs: $forgeProject" >&2
		mkdir -p "$EXPORT_PATH/$forgeProject" || return 1
		forgeRequires="$forgeRequiresPath" ; [ "$forgeRequires" != "/dev/stdin" ] || forgeRequires=<( printf '%s\n' "$forgeRequiresText" )
		forgeProvides="$forgeProvidesPath" ; [ "$forgeProvides" != "/dev/stdin" ] || forgeProvides=<( printf '%s\n' "$forgeProvidesText" )
		forgeDeclares="$forgeDeclaresPath" ; [ "$forgeDeclares" != "/dev/stdin" ] || forgeDeclares=<( printf '%s\n' "$forgeDeclaresText" )
		LC_ALL=C awk -v forgeProject="$forgeProject" -v sourceRoot="$MDSC_SOURCE" -v outDir="$EXPORT_PATH/$forgeProject" \
			-f "$MDSC_SOURCE/myx/mdci-packages-myx/setup.machine-mgit/sh-lib/ForgeSeedCsvs.awk" \
			"$forgeRequires" "$forgeProvides" "$forgeDeclares" \
			|| return 1
	done <<<"$forgeProjects"
fi
