# Open Letter payout notes

Copyright 2026 Thomas Christopher Nevin. Licensed under the Open Letter License, Enterprise class (`LICENSES/LicenseRef-OpenLetter-Enterprise.txt`).

Open Letter is in Developer Alpha preview. This is for evaluation.

This is the tool a project pins as a submodule to share sponsorships with its contributors through Open Letter. It writes one git note for each merged pull request, naming the author's GitHub account, and one for each change to the project's price or settings file. It runs on the maintainer's own machine, with the maintainer's own git. Nothing of Open Letter's runs in your repository or writes to it.

## Set up

The generator at https://openletter.cc/sponsor-generator/ gives these lines with your account id filled in:

```sh
git submodule add https://github.com/open-letter-cc/payments .openletter/payout
sh .openletter/payout/basic/setup.sh github:<your GitHub account id>
git add .gitmodules .openletter
git commit -m "Open Letter payouts"
git push
```

Your commit of the submodule is your agreement to that version of the tool.

## What it does

- `basic/setup.sh` writes `.openletter/price.json` and `.openletter/payout-settings.json` where they are absent, and a `post-merge` hook. It never overwrites a file or a hook of yours.
- `basic/write-notes.sh` runs from that hook after each pull, or by hand. It notes every published merged pull request and settings change not yet noted, on `refs/notes/openletter-payout` and `refs/notes/openletter-payout-settings`. It signs the notes commit with your git signing key when you have one set.
- `basic/test.sh` runs both against a scratch repository.

It needs git, curl, awk and sha256sum.
