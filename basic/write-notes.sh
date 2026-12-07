#!/bin/sh
# Copyright 2026 Thomas Christopher Nevin
# SPDX-License-Identifier: LicenseRef-OpenLetter-Enterprise
#
# write-notes.sh: the basic payout tier's notes writer (basic_note,
# note_written_once). It runs on the maintainer's own machine, from this
# submodule pinned at .openletter/payout: by the post-merge hook after a pull,
# or by hand from anywhere inside the repository:
#
#   sh .openletter/payout/basic/write-notes.sh
#
# It notes every merged pull request and every change to the price or settings
# file that is published and not yet noted. Needs git, curl, awk and sha256sum.
#
# Inputs it works out, which may be given instead:
#   OLRE_PROJECT   the project's path at its provider (owner/name)
#   OLRE_PROVIDER  the provider's address (https://api.github.com)
#   OLRE_LIMIT     how many commits back it looks (200)

set -eu

PRICE=.openletter/price.json
SETTINGS=.openletter/payout-settings.json
MERGE_REF=refs/notes/openletter-payout
SETTINGS_REF=refs/notes/openletter-payout-settings
PROVIDER=${OLRE_PROVIDER:-https://api.github.com}
LIMIT=${OLRE_LIMIT:-200}

say() { echo "payout notes: $1"; }
refuse() { echo "payout notes: $1" >&2; exit 2; }
fail() { echo "payout notes: $1" >&2; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)
cd "$(git rev-parse --show-toplevel)"
TOOL=$(git -C "$HERE" rev-parse HEAD)

PROJECT=${OLRE_PROJECT:-}
if [ -z "$PROJECT" ]; then
	url=$(git remote get-url origin 2>/dev/null) || refuse "this repository has no origin"
	PROJECT=$(printf '%s\n' "$url" | sed -n -e 's#^git@github\.com:##p' -e 's#^ssh://git@github\.com/##p' -e 's#^https://github\.com/##p' -e 's#^https://[^@/]*@github\.com/##p')
	PROJECT=${PROJECT%/}
	PROJECT=${PROJECT%.git}
fi
case "$PROJECT" in */*/*|/*|*/|'') refuse "origin is not a GitHub repository" ;; */*) ;; *) refuse "origin is not a GitHub repository" ;; esac

# The provider's record, read as the maintainer when their own sign-in is at hand.
TOKEN=${GITHUB_TOKEN:-}
if [ -z "$TOKEN" ] && command -v gh >/dev/null 2>&1; then TOKEN=$(gh auth token 2>/dev/null || true); fi
record() {
	if [ -n "$TOKEN" ]; then
		curl -fsS -H 'Accept: application/vnd.github+json' -H "Authorization: Bearer $TOKEN" "$PROVIDER/$1"
	else
		curl -fsS -H 'Accept: application/vnd.github+json' "$PROVIDER/$1"
	fi
}

# "<number> <author account id>" of the merged pull request whose merge commit is $1, or nothing.
pull_of() {
	body=$(record "repos/$PROJECT/commits/$1/pulls") || return 1
	printf '%s\n' "$body" | tr -d '\r' | awk -v sha="$1" '
		/^  \{/ { num = ""; uid = ""; msha = ""; merged = 0; inuser = 0 }
		/^    "number": / { v = $2; gsub(/[^0-9]/, "", v); num = v }
		/^    "user": \{/ { inuser = 1 }
		inuser && /^      "id": / { v = $2; gsub(/[^0-9]/, "", v); uid = v; inuser = 0 }
		/^    "merged_at": "/ { merged = 1 }
		/^    "merge_commit_sha": "/ { v = $2; gsub(/[",]/, "", v); msha = v }
		/^  \}/ { if (merged && msha == sha && num != "" && uid != "") { print num, uid; exit } }'
}

REPO=
repo_id() {
	[ -n "$REPO" ] && return 0
	body=$(record "repos/$PROJECT") || fail "GitHub did not answer; nothing was written"
	id=$(printf '%s\n' "$body" | tr -d '\r' | awk '/^  "id": / { v = $2; gsub(/[^0-9]/, "", v); print v; exit }')
	case "$id" in ''|*[!0-9]*) fail "GitHub did not give this repository's id; nothing was written" ;; esac
	REPO="github---$id"
}

hash() { git show "$1:$2" | sha256sum | cut -d' ' -f1; }
blob() { git rev-parse -q --verify "$1:$2" 2>/dev/null || true; }
noted() { git notes --ref="$1" show "$2" >/dev/null 2>&1; }

# Take a notes ref as the remote has it; print its tip, or nothing when the remote has none.
take() {
	seen=0
	git ls-remote --exit-code -q origin "$1" >/dev/null 2>&1 || seen=$?
	case "$seen" in
	0) git fetch -q origin "+$1:$1" && git rev-parse "$1" ;;
	2) git update-ref -d "$1" 2>/dev/null || true ;;
	*) fail "origin could not be read; nothing was written" ;;
	esac
}

# Make a ref's new notes one commit on top of $2, signed when a signing key is set, and push it.
publish() {
	tree=$(git rev-parse "$1^{tree}")
	sign=
	if [ "$(git config --bool commit.gpgsign 2>/dev/null || true)" = true ] || [ -n "$(git config user.signingkey 2>/dev/null || true)" ]; then sign=-S; fi
	if [ -n "$2" ]; then
		commit=$(git commit-tree $sign "$tree" -p "$2" -m "Open Letter payout notes: $3")
	else
		commit=$(git commit-tree $sign "$tree" -m "Open Letter payout notes: $3")
	fi
	git update-ref "$1" "$commit"
	git push -q origin "$1" 2>/dev/null
}

git fetch -q origin 2>/dev/null || fail "origin could not be read; nothing was written"
TIP=$(git rev-parse -q --verify refs/remotes/origin/HEAD 2>/dev/null || git rev-parse -q --verify refs/remotes/origin/main 2>/dev/null || git rev-parse -q --verify refs/remotes/origin/master 2>/dev/null) || refuse "origin's default branch was not found"

try=1
while [ "$try" -le 3 ]; do
	merge_base=$(take "$MERGE_REF") || exit 1
	settings_base=$(take "$SETTINGS_REF") || exit 1

	walked=
	count=0
	for c in $(git rev-list --first-parent -n "$LIMIT" "$TIP"); do
		[ -n "$(blob "$c" "$PRICE")" ] && [ -n "$(blob "$c" "$SETTINGS")" ] || break
		noted "$MERGE_REF" "$c" && break
		walked="$c $walked"
		count=$((count + 1))
	done
	[ "$count" -lt "$LIMIT" ] || say "looked back $LIMIT commits and stopped; set OLRE_LIMIT to look further"

	merges=0
	changes=0
	for c in $walked; do
		if ! noted "$SETTINGS_REF" "$c"; then
			if [ "$(blob "$c" "$PRICE")" != "$(blob "$c^" "$PRICE")" ] || [ "$(blob "$c" "$SETTINGS")" != "$(blob "$c^" "$SETTINGS")" ]; then
				repo_id
				git notes --ref="$SETTINGS_REF" add -m "$(printf '{"format":"openletter-payout-settings-note/1","repo":"%s","commit":"%s","price_sha256":"%s","settings_sha256":"%s","tool":"%s"}' \
					"$REPO" "$c" "$(hash "$c" "$PRICE")" "$(hash "$c" "$SETTINGS")" "$TOOL")" "$c" >/dev/null
				changes=$((changes + 1))
			fi
		fi
		found=$(pull_of "$c") || fail "GitHub did not answer; nothing was written"
		[ -n "$found" ] || continue
		repo_id
		git notes --ref="$MERGE_REF" add -m "$(printf '{"format":"openletter-payout-note/1","repo":"%s","pr":%s,"merge":"%s","author":"github:%s","price_sha256":"%s","settings_sha256":"%s","tool":"%s"}' \
			"$REPO" "${found% *}" "$c" "${found#* }" "$(hash "$c" "$PRICE")" "$(hash "$c" "$SETTINGS")" "$TOOL")" "$c" >/dev/null
		merges=$((merges + 1))
	done

	[ "$merges" -gt 0 ] || [ "$changes" -gt 0 ] || exit 0
	pushed=yes
	if [ "$changes" -gt 0 ]; then publish "$SETTINGS_REF" "$settings_base" "$changes settings" || pushed=no; fi
	if [ "$pushed" = yes ] && [ "$merges" -gt 0 ]; then publish "$MERGE_REF" "$merge_base" "$merges merged" || pushed=no; fi
	if [ "$pushed" = yes ]; then
		say "$merges merged pull request(s) and $changes settings change(s) noted"
		exit 0
	fi
	sleep "$try"
	try=$((try + 1))
done
fail "the notes could not be pushed in 3 tries"
