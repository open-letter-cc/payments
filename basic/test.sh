#!/bin/sh
# Copyright 2026 Thomas Christopher Nevin
# SPDX-License-Identifier: LicenseRef-OpenLetter-Enterprise
#
# test.sh: runs the notes writer and the setup against a scratch remote and a
# provider's record kept as files. Run: sh basic/test.sh   (exit 0 = all passed)

set -eu

SRC=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T"
G="git -c user.name=maintainer -c user.email=m@example.com -c commit.gpgsign=false -c core.autocrlf=false"
passed=0
ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { echo "FAIL $1"; exit 1; }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', wanted '$3'"; }

# The provider's record, as files: repos/o/r and repos/o/r/commits/<sha>/pulls.
P="$T/provider"
mkdir -p "$P/repos/o"
printf '{\n  "id": 42,\n  "name": "r"\n}\n' > "$P/repos/o/r.json"
rec_none() { mkdir -p "$P/repos/o/r/commits/$1"; printf '[\n\n]\n' > "$P/repos/o/r/commits/$1/pulls"; }
rec_pull() { # sha number author-id
	mkdir -p "$P/repos/o/r/commits/$1"
	printf '[\n  {\n    "url": "u",\n    "id": 999,\n    "number": %s,\n    "state": "closed",\n    "user": {\n      "login": "someone",\n      "id": %s\n    },\n    "merged_at": "2026-12-08T00:00:00Z",\n    "merge_commit_sha": "%s",\n    "head": {\n      "user": {\n        "id": 555\n      }\n    }\n  }\n]\n' "$2" "$3" "$1" > "$P/repos/o/r/commits/$1/pulls"
}
# curl reads the files; "repos/o/r" is both a file and a folder in the record, so the file is r.json.
mkdir -p "$T/bin"
cat > "$T/bin/curl" <<EOF
#!/bin/sh
for last; do :; done
path=\${last#file://$P/}
if [ "\$path" = repos/o/r ]; then cat "$P/repos/o/r.json"; else cat "$P/\$path" 2>/dev/null || exit 22; fi
EOF
chmod +x "$T/bin/curl"
PATH="$T/bin:$PATH"
export OLRE_PROJECT=o/r OLRE_PROVIDER="file://$P" GITHUB_TOKEN=

git init -q --bare -b main remote.git
mkdir -p tool/basic && cp "$SRC/write-notes.sh" "$SRC/setup.sh" tool/basic/ && (cd tool && git init -q && $G add . && $G commit -qm tool)
git clone -q remote.git m 2>/dev/null
cd m
git config user.name maintainer; git config user.email m@example.com; git config commit.gpgsign false; git config core.autocrlf false
mkdir -p .openletter && cp -r ../tool .openletter/payout
echo .openletter/payout > .gitignore
run() { sh .openletter/payout/basic/write-notes.sh; }
commit() { git add -A && git commit -qm "$1" && git rev-parse HEAD; }

echo before > f; C0=$(commit "before the project took part"); rec_none "$C0"

out=$(sh .openletter/payout/basic/setup.sh github:123)
is "setup writes the price file" "$(grep -c '"licensor": "github:123"' .openletter/price.json)" 1
is "setup writes the hook" "$(grep -c 'write-notes.sh || true' .git/hooks/post-merge)" 1
sh .openletter/payout/basic/setup.sh github:999 >/dev/null
is "a second setup changes nothing" "$(grep -c 'github:123' .openletter/price.json)" 1
if sh .openletter/payout/basic/setup.sh alice 2>/dev/null; then bad "setup refuses a licensor that is not an account id"; else ok "setup refuses a licensor that is not an account id"; fi

C1=$(commit "take part"); rec_none "$C1"
echo a > f; C2=$(commit "Merge pull request #1"); rec_pull "$C2" 1 7
echo b > f; C3=$(commit "a direct push"); rec_none "$C3"
printf '{"format":"openletter-payout-settings/1","split":{"github:7":1000000}}\n' > .openletter/payout-settings.json
echo c > f; C4=$(commit "a squash (#2) that also changes the settings"); rec_pull "$C4" 2 9
git push -q origin HEAD:main; git remote set-head origin main

is "the first run says what it noted" "$(run)" "payout notes: 2 merged pull request(s) and 2 settings change(s) noted"
note() { git notes --ref="$1" show "$2" 2>/dev/null || true; }
field() { printf '%s' "$1" | sed -n "s/.*\"$2\":\"\{0,1\}\([^\",}]*\).*/\1/p"; }
N2=$(note openletter-payout "$C2"); N4=$(note openletter-payout "$C4")
is "the note names the pull request" "$(field "$N2" pr)" 1
is "the author is the provider's record's, not the head's" "$(field "$N2" author)" "github:7"
is "the repository is the provider's id" "$(field "$N2" repo)" "github---42"
is "the hash is of the settings in the noted commit" "$(field "$N2" settings_sha256)" "$(git show "$C2:.openletter/payout-settings.json" | sha256sum | cut -d' ' -f1)"
is "a later merge names the later settings" "$(field "$N4" settings_sha256)" "$(git show "$C4:.openletter/payout-settings.json" | sha256sum | cut -d' ' -f1)"
is "a direct push gets no merge note" "$(note openletter-payout "$C3")" ""
is "the commit before taking part gets no note" "$(note openletter-payout-settings "$C0")" ""
is "taking part is a settings note" "$(field "$(note openletter-payout-settings "$C1")" commit)" "$C1"
is "the settings change is a settings note" "$(field "$(note openletter-payout-settings "$C4")" commit)" "$C4"
is "each ref's notes are one commit" "$(git rev-list --count refs/notes/openletter-payout)" 1
is "the remote holds the notes" "$(git ls-remote origin refs/notes/openletter-payout | cut -f1)" "$(git rev-parse refs/notes/openletter-payout)"
is "a second run writes nothing and says nothing" "$(run)" ""

# A second machine writes first; this one is stale and still gets its note in, losing neither.
cd .. && git clone -q remote.git b 2>/dev/null && cd b
git config user.name other; git config user.email o@example.com; git config commit.gpgsign false; git config core.autocrlf false
mkdir -p .openletter && cp -r ../tool .openletter/payout
echo d > f; C5=$(commit "Merge pull request #3"); rec_pull "$C5" 3 7
git push -q origin HEAD:main
cd ../m
BEFORE=$(git rev-parse refs/notes/openletter-payout)
(cd ../b && git fetch -q origin && git remote set-head origin main && run >/dev/null)
echo e > m6; C6=$(commit "Merge pull request #4"); rec_pull "$C6" 4 9
git pull -q --rebase origin main 2>/dev/null; C6=$(git rev-parse HEAD); rec_pull "$C6" 4 9
git push -q origin HEAD:main
is "this machine's notes ref is stale" "$(git rev-parse refs/notes/openletter-payout)" "$BEFORE"
run >/dev/null
is "the other machine's note is kept" "$(field "$(note openletter-payout "$C5")" pr)" 3
is "this machine's note is added on top" "$(field "$(note openletter-payout "$C6")" pr)" 4
is "three writes, three commits, none lost" "$(git rev-list --count refs/notes/openletter-payout)" 3

# The provider does not answer: nothing is written, and the merge is noted on the next run.
echo g > f; C7=$(commit "Merge pull request #5"); git push -q origin HEAD:main
if run 2>/dev/null; then bad "a provider that does not answer stops the run"; else ok "a provider that does not answer stops the run"; fi
is "nothing was pushed" "$(git ls-remote origin refs/notes/openletter-payout | cut -f1)" "$(git rev-parse "refs/notes/openletter-payout")"
rec_pull "$C7" 5 7
run >/dev/null
is "the next run notes it" "$(field "$(note openletter-payout "$C7")" pr)" 5

# With a signing key set, the notes commit is signed with it.
if command -v ssh-keygen >/dev/null 2>&1; then
	ssh-keygen -q -t ed25519 -N '' -f "$T/key" >/dev/null
	git config gpg.format ssh; git config user.signingkey "$T/key.pub"
	echo h > f; C8=$(commit "Merge pull request #6"); rec_pull "$C8" 6 9; git push -q origin HEAD:main
	run >/dev/null
	is "the notes commit is signed with the maintainer's key" "$(git cat-file -p refs/notes/openletter-payout | grep -c '^gpgsig ')" 1
	git config --unset user.signingkey
fi

# The hook: a pull that brings a merge writes its note, and never fails the pull.
cd ../b && echo i > f2 && C9=$(commit "Merge pull request #7") && rec_pull "$C9" 7 7 && git pull -q --rebase origin main 2>/dev/null && C9=$(git rev-parse HEAD) && rec_pull "$C9" 7 7 && git push -q origin HEAD:main
cd ../m && git pull -q origin main >/dev/null 2>&1
is "a pull writes the note through the hook" "$(field "$(note openletter-payout "$C9")" pr)" 7

echo "$passed passed"
