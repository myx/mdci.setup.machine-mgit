#!/usr/bin/env bash
# ^^^ for syntax checking in the editor only

# For each project declaring image-prepare:forge-seed-csvs, writes the forge seed CSVs into its
# export folder. The runner sources this file inside an `if`, so every failure returns by itself.

forgeDeclares="$( DistroSystemContext --index-declares cat )" || return 1
forgeProjects="$( awk '($2 == "image-prepare:forge-seed-csvs" || index($2, "image-prepare:forge-seed-csvs:") == 1) && !seen[$1]++ { print $1 ; }' <<<"$forgeDeclares" )" || return 1

if [ -n "$forgeProjects" ] ; then
	forgeRequires="$( DistroSystemContext --index-requires cat )" || return 1
	forgeProvides="$( DistroSystemContext --index-provides cat )" || return 1

	while IFS= read -r forgeProject ; do
		echo "forge-seed-csvs: $forgeProject" >&2
		mkdir -p "$EXPORT_PATH/$forgeProject" || return 1
		LC_ALL=C awk -v forgeProject="$forgeProject" -v sourceRoot="$MDSC_SOURCE" -v outDir="$EXPORT_PATH/$forgeProject" \
			-f "$MDSC_SOURCE/myx/mdci-packages-myx/setup.machine-mgit/sh-lib/ForgeSeedCsvs.awk" \
			<( printf '%s\n' "$forgeRequires" ) \
			<( printf '%s\n' "$forgeProvides" ) \
			<( printf '%s\n' "$forgeDeclares" ) \
			|| return 1
	done <<<"$forgeProjects"
fi
