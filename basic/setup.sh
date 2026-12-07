#!/bin/sh
# Copyright 2026 Thomas Christopher Nevin
# SPDX-License-Identifier: LicenseRef-OpenLetter-Enterprise
#
# setup.sh: sets a repository up for the basic payout tier (basic_setup,
# files_made_never_overwritten). Run once from the repository's top folder,
# after the submodule is added at .openletter/payout:
#
#   sh .openletter/payout/basic/setup.sh github:<the licensor's GitHub account id>
#
# The generator page gives this line with the id filled in.

set -eu

refuse() { echo "setup: $1" >&2; exit 2; }

LICENSOR=${1:-}
case "$LICENSOR" in github:[1-9]*) ;; *) refuse "give the licensor as github:<account id>; the generator page fills it in" ;; esac
case "$LICENSOR" in github:*[!0-9]*) refuse "give the licensor as github:<account id>; the generator page fills it in" ;; esac
[ -e .git ] || refuse "run this from the repository's top folder"
HERE=$(dirname "$0")
[ -f "$HERE/write-notes.sh" ] || refuse "the payout tool is not at $HERE"

mkdir -p .openletter
PRICE=.openletter/price.json
SETTINGS=.openletter/payout-settings.json
if [ -f "$PRICE" ]; then
	echo "setup: $PRICE is already here; left as it is"
else
	printf '{\n  "format": "openletter-price/1",\n  "currency": "usd",\n  "licensor": "%s"\n}\n' "$LICENSOR" > "$PRICE"
	echo "setup: wrote $PRICE"
fi
if [ -f "$SETTINGS" ]; then
	echo "setup: $SETTINGS is already here; left as it is"
else
	printf '{\n  "format": "openletter-payout-settings/1",\n  "split": "default"\n}\n' > "$SETTINGS"
	echo "setup: wrote $SETTINGS (each merged pull request counts the same)"
fi

RUN='sh .openletter/payout/basic/write-notes.sh || true'
HOOK=$(git rev-parse --git-path hooks/post-merge)
if [ -f "$HOOK" ]; then
	if grep -q 'payout/basic/write-notes.sh' "$HOOK"; then
		echo "setup: the post-merge hook already runs the notes writer"
	else
		echo "setup: you have a post-merge hook of your own; left as it is. Add this line to it:"
		echo "  $RUN"
	fi
else
	mkdir -p "$(dirname "$HOOK")"
	printf '#!/bin/sh\n# Open Letter payout notes: written after each pull; never fails the pull.\n%s\n' "$RUN" > "$HOOK"
	chmod +x "$HOOK"
	echo "setup: wrote the post-merge hook; notes are written after each pull"
fi
echo "setup: now commit and push:"
echo "  git add .gitmodules .openletter"
echo "  git commit -m \"Open Letter payouts\""
echo "  git push"
echo "setup: to write notes by hand at any time: sh .openletter/payout/basic/write-notes.sh"
