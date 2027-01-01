#!/usr/bin/awk -f
#
# Writes users.csv, users.sshkeys.csv, users.aliases.csv, teams.members.csv and users.csv.generated of one forge project.
# Takes: -v forgeProject= -v sourceRoot= -v outDir= , then three index files of "<project> <value>"
# rows: requires, provides, declares. Writes nothing when anything is refused. Contract: MAGIC.md.

function refuse(refuseText) {
	print "⛔ ERROR: ForgeSeedCsvs: " forgeProject ": " refuseText > "/dev/stderr"
	refusedRun = 1
	exit 1
}

# every account project behind one requirement value, including through non-account requirements; a ":tag" marks the projects the value names
function collectAccounts(startValue, foundSet,    queueList, queueHead, queueTail, partList, partCount, partNo, reqValue, reqName, reqNo, ownerName) {
	queueList[queueTail = 1] = startValue
	for (queueHead = 1 ; queueHead <= queueTail ; queueHead++) {
		reqValue = queueList[queueHead]
		reqName = reqValue
		sub(/:.*/, "", reqName)
		if (!(reqName in providerList)) {
			if (index(reqValue, "accounts/") == 1) refuse("no project provides " reqName)
			continue
		}
		partCount = split(providerList[reqName], partList, " ")
		for (partNo = 1 ; partNo <= partCount ; partNo++) {
			ownerName = partList[partNo]
			if (index(reqValue, "accounts/") == 1) {
				if (reqValue ~ /:admins(:|$)/) taggedAdmin[ownerName] = 1
				if (reqValue ~ /:readers(:|$)/) taggedReader[ownerName] = 1
			}
			if (ownerName in foundSet) continue
			foundSet[ownerName] = 1
			for (reqNo = 1 ; reqNo <= requireCount[ownerName] ; reqNo++) queueList[++queueTail] = requireValue[ownerName, reqNo]
		}
	}
}

function oneValue(ownerName, lineName, mustExist,    lineValue) {
	if (lineCount[ownerName, lineName] > 1) refuse(ownerName ": more than one " lineName " line")
	if (!lineCount[ownerName, lineName]) {
		if (mustExist) refuse(ownerName ": no " lineName " line")
		return ""
	}
	lineValue = lineText[ownerName, lineName, 1]
	if (lineValue == "") refuse(ownerName ": empty " lineName " line")
	# the consumers split on commas and put the fields into JSON as they are
	if (lineValue ~ /[",\\]/) refuse(ownerName ": " lineName " holds a character the seed cannot carry")
	return lineValue
}

function sortList(sortItems, sortCount,    sortNo, backNo, heldItem) {
	for (sortNo = 2 ; sortNo <= sortCount ; sortNo++) {
		heldItem = sortItems[sortNo]
		for (backNo = sortNo - 1 ; backNo >= 1 && sortItems[backNo] "" > heldItem "" ; backNo--) sortItems[backNo + 1] = sortItems[backNo]
		sortItems[backNo + 1] = heldItem
	}
}

FILENAME == ARGV[1] {
	requireValue[$1, ++requireCount[$1]] = $2
	next
}

FILENAME == ARGV[2] {
	providerList[$2] = providerList[$2] " " $1
	if (index($2, "install-user-") == 1 && (colonAt = index($2, ":"))) {
		lineName = substr($2, 1, colonAt - 1)
		lineText[$1, lineName, ++lineCount[$1, lineName]] = substr($2, colonAt + 1)
	}
	next
}

index($2, "mdci-account:") == 1 {
	declText = substr($2, length("mdci-account:") + 1)
	if (colonAt = index(declText, ":")) {
		lineName = "mdci-account:" substr(declText, 1, colonAt - 1)
		lineText[$1, lineName, ++lineCount[$1, lineName]] = substr(declText, colonAt + 1)
	}
	next
}

$1 == forgeProject && index($2, "image-prepare:forge-seed-csvs:") == 1 {
	declText = substr($2, length("image-prepare:forge-seed-csvs:") + 1)
	if (index(declText, "users:accounts/") == 1) {
		userValue[++userCount] = substr(declText, length("users:") + 1)
		next
	}
	if (split(declText, declParts, ":") != 3 || declParts[1] != "team" || declParts[2] !~ /^[A-Za-z0-9._-]+$/) refuse("unreadable declaration " $2)
	teamAccounts[declParts[2]] = teamAccounts[declParts[2]] " " declParts[3]
}

END {
	if (refusedRun) exit 1

	for (reqNo = 1 ; reqNo <= requireCount[forgeProject] ; reqNo++) collectAccounts(requireValue[forgeProject, reqNo], forgeSet)
	for (ownerName in forgeSet) requiredSet[ownerName] = 1
	# declared users are forge users only: the project does not require them, so no host account is made
	for (userNo = 1 ; userNo <= userCount ; userNo++) collectAccounts(userValue[userNo], forgeSet)

	nameCount = split("fullname username email ssh-key google-oauth2-id forge-login", nameList, " ")
	for (ownerName in forgeSet) {
		hasNew = hasOld = 0
		for (nameNo = 1 ; nameNo <= nameCount ; nameNo++) {
			if ((ownerName, "mdci-account:" nameList[nameNo]) in lineCount) hasNew = 1
			if ((ownerName, "install-user-" nameList[nameNo]) in lineCount) hasOld = 1
		}
		for (nameNo = 1 ; nameNo <= nameCount ; nameNo++) {
			newName = "mdci-account:" nameList[nameNo]
			oldName = "install-user-" nameList[nameNo]
			if (!hasNew) lineCount[ownerName, newName] = lineCount[ownerName, oldName] + 0
			else if (hasOld && lineCount[ownerName, newName] + 0 != lineCount[ownerName, oldName] + 0) refuse(ownerName ": " newName " and " oldName " differ")
			for (lineNo = 1 ; lineNo <= lineCount[ownerName, newName] ; lineNo++) {
				if (!hasNew) lineText[ownerName, newName, lineNo] = lineText[ownerName, oldName, lineNo]
				else if (hasOld && lineText[ownerName, newName, lineNo] "" != lineText[ownerName, oldName, lineNo] "") refuse(ownerName ": " newName " and " oldName " differ")
			}
		}

		if (!lineCount[ownerName, "mdci-account:username"]) continue
		if (lineCount[ownerName, "mdci-account:forge-login"]) loginName = oneValue(ownerName, "mdci-account:forge-login", 1)
		else {
			loginName = oneValue(ownerName, "mdci-account:email", 1)
			if (loginName !~ /^[^@]+@[^@]+$/) refuse(ownerName ": mdci-account:email is no mail address")
			sub(/@.*/, "", loginName)
		}
		if (loginName !~ /^[A-Za-z0-9._-]+$/) refuse(ownerName ": login holds a character the forge refuses")
		if (loginName in loginOwner) refuse("two accounts with the login " loginName ": " loginOwner[loginName] ", " ownerName)
		loginOwner[loginName] = ownerName
		loginList[++loginCount] = loginName
	}
	if (!loginCount) refuse("no account is required")
	sortList(loginList, loginCount)

	for (loginNo = 1 ; loginNo <= loginCount ; loginNo++) {
		ownerName = loginOwner[loginList[loginNo]]
		mailOwner[tolower(oneValue(ownerName, "mdci-account:email", 1))] = ownerName
	}

	usersText = "username,fullname,email,is_admin,google_oauth2_id\n"
	keysText = "username,key\n"
	aliasText = "username,email\n"
	for (loginNo = 1 ; loginNo <= loginCount ; loginNo++) {
		loginName = loginList[loginNo]
		ownerName = loginOwner[loginName]
		fullName = oneValue(ownerName, "mdci-account:fullname", 1)
		gsub(/\+/, " ", fullName)
		googleId = oneValue(ownerName, "mdci-account:google-oauth2-id", 0)
		usersText = usersText loginName "," fullName "," oneValue(ownerName, "mdci-account:email", 1) \
			"," (ownerName in taggedAdmin ? "true" : "false") "," (googleId == "" ? "null" : googleId) \
			(ownerName in taggedReader ? ",readers" : "") "\n"

		for (aliasNo = 1 ; aliasNo <= lineCount[ownerName, "mdci-account:email-alias"] ; aliasNo++) {
			aliasMail = lineText[ownerName, "mdci-account:email-alias", aliasNo]
			if (aliasMail !~ /^[^@",\\]+@[^@",\\]+$/) refuse(ownerName ": mdci-account:email-alias is no mail address")
			if (tolower(aliasMail) in mailOwner) refuse("address " aliasMail " is declared twice: " mailOwner[tolower(aliasMail)] ", " ownerName)
			mailOwner[tolower(aliasMail)] = ownerName
			aliasText = aliasText loginName "," aliasMail "\n"
		}
		rowCount = 0
		split("", wordCount)
		split("", titleSeen)
		for (keyNo = 1 ; keyNo <= lineCount[ownerName, "mdci-account:ssh-key"] ; keyNo++) {
			keyPath = lineText[ownerName, "mdci-account:ssh-key", keyNo]
			if (index("/" keyPath "/", "/../") || index(keyPath, "/") == 1) refuse(ownerName ": key path leaves the project: " keyPath)
			keyFile = sourceRoot "/" ownerName "/" keyPath
			keyRows = 0
			while ((readStatus = (getline keyLine < keyFile)) > 0) {
				sub(/\r$/, "", keyLine)
				if (keyLine == "" || keyLine ~ /^#/) continue
				# the line is never printed: it may be a private key
				if (keyLine !~ /^(ssh-|ecdsa-|sk-)[^ ]* [A-Za-z0-9+\/=]+( |$)/) refuse(ownerName ": not a public key in " keyPath)
				if (keyLine ~ /[",\\]/) refuse(ownerName ": key comment holds a character the seed cannot carry in " keyPath)
				# the consumers title a key by its comment, so a key without one takes the login
				if (split(keyLine, keyParts, " ") < 3) keyParts[3] = loginName
				rowHead[++rowCount] = keyParts[1] " " keyParts[2]
				rowWord[rowCount] = keyParts[3]
				rowRest[rowCount] = keyLine
				if (!sub(/^[^ ]+ +[^ ]+ +[^ ]+/, "", rowRest[rowCount])) rowRest[rowCount] = ""
				rowFile[rowCount] = keyPath
				sub(/.*\//, "", rowFile[rowCount])
				wordCount[keyParts[3]]++
				keyRows++
			}
			close(keyFile)
			if (readStatus < 0) refuse(ownerName ": cannot read key file " keyPath)
			if (!keyRows) refuse(ownerName ": no key in " keyPath)
		}
		# a forge refuses a second key under one title, and forgejo-setup.sh titles by the first word alone
		for (rowNo = 1 ; rowNo <= rowCount ; rowNo++) {
			keyTitle = rowWord[rowNo] (wordCount[rowWord[rowNo]] > 1 ? ":" rowFile[rowNo] : "")
			if (keyTitle in titleSeen) refuse(ownerName ": two keys titled " keyTitle)
			titleSeen[keyTitle] = 1
			keysText = keysText loginName "," rowHead[rowNo] " " keyTitle rowRest[rowNo] "\n"
		}
	}

	# users.csv is composed by now, so a tag met in a team closure changes nothing
	teamCount = 0
	teamAccounts["maintainers"] = teamAccounts["maintainers"]
	for (teamName in teamAccounts) teamList[++teamCount] = teamName
	sortList(teamList, teamCount)
	teamsText = "teamname,username\n"
	for (teamNo = 1 ; teamNo <= teamCount ; teamNo++) {
		split("", memberSet)
		partCount = split(teamAccounts[teamList[teamNo]], accountList, " ")
		for (partNo = 1 ; partNo <= partCount ; partNo++) {
			if (index(accountList[partNo], "accounts/") != 1) refuse("team " teamList[teamNo] " names no accounts/ value: " accountList[partNo])
			split("", oneSet)
			collectAccounts(accountList[partNo], oneSet)
			for (ownerName in oneSet) memberSet[ownerName] = 1
		}
		if (teamList[teamNo] == "maintainers") for (ownerName in requiredSet) memberSet[ownerName] = 1
		# a team holds only users the forge itself requires
		for (loginNo = 1 ; loginNo <= loginCount ; loginNo++) {
			if (loginOwner[loginList[loginNo]] in memberSet) teamsText = teamsText teamList[teamNo] "," loginList[loginNo] "\n"
		}
	}
	printf "%s", usersText > (outDir "/users.csv")
	printf "%s", keysText > (outDir "/users.sshkeys.csv")
	printf "%s", aliasText > (outDir "/users.aliases.csv")
	printf "%s", teamsText > (outDir "/teams.members.csv")
	# forgejo-seed reads this mark: a generated list is the whole set of users
	printf "" > (outDir "/users.csv.generated")
}
