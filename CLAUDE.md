# Working rules for this repo

## CI: every run costs the owner time and money
- **Batch changes. Never push small fixes one after another.** Each push to a PR branch starts a CI run (one macOS job + Linux). Collect all edits, check them locally (`bash -n`, brace balance, core tests via `swift test --package-path MenaceCore`), then push once.
- **Doc-only or non-code commits get `[skip ci]`** in the commit message.
- **At most one screenshot run at a time.** Before starting a manual (`workflow_dispatch`) run, list running runs and cancel any stale ones first. Never start a new one while another is in progress for the same branch unless the old one is cancelled.
- Manual runs take screenshots only (no tests); PR runs test only. Don't add steps back to either without being asked.
- **PRs run the quick checks only** (core tests, a build and the in-app unit tests, a few minutes); merge when they pass. The slow UI tests run only alongside a TestFlight build; fix anything they catch before the build is submitted.
- Don't re-run CI "to check". Read the logs of the run that exists.
- **Mac minutes cost 10× Linux minutes** (private repo). Mac jobs run only on PRs that touch the app and on TestFlight builds; merging to main builds nothing. Don't add Mac jobs, shards or triggers without being asked; anything that can run on Linux runs on Linux. Mac jobs use Intel runners (`macos-15-intel`, same price) because GitHub's Apple-chip pool was full for hours at a time, except the UI tests (they time out on Intel) and the TestFlight upload (Intel runners break cloud signing), which stay on `macos-15`.

## Review with the owner
- Screens are reviewed one at a time with **four** options: A (current) / B / C / D, with at least one bold option aimed at virality. Collect all picks, then apply them in **one** push at the end.
- **Every option is a real screenshot of that screen: 4 screens per choice**, never one screenshot plus text describing the others. Build B–D behind `Variant.on("S3B")` (DEBUG-only `-LMVariant`), shoot them all with the `new` tour (`abcd`), then keep the picked branch and delete the others.
- Nothing is merged until the owner approves every screen.
