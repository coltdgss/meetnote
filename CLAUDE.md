# Meet Note (A001): rules for AI sessions

- Meeting recorder in Flutter for Android and Windows. Users bring their own API keys, data stays on the device, and there is no server of our own.
- The Owner also develops this app from another project and merges straight into `main`. Fetch `main` before you start, and keep PRs small so they merge cleanly.
- Branches: `main` is the working line. `gsslabs/a001-commercial` is the commercial line and receives every change from `main` until release.
- Flavors: `full` is the GitHub build and `play` is the Google Play build. The commercial release is sold outside Vietnam only.
- Interface text goes through `t(key)` in `lib/l10n*.dart`: Vietnamese and Japanese in `lib/l10n.dart`, every other language in its own file. No hard-coded UI text.
- Never write API keys or meeting content (audio, transcripts, reports) to logs or analytics.
- Add user-visible changes to the "Chưa phát hành" section of `CHANGELOG.md`, in the existing style.
- Checks before a PR: `flutter analyze` and `flutter test` (the same as `.github/workflows/android.yml`). If you change `tool/build_dict.py`, also run `python3 tool/test_build_dict.py`.
- AI never merges, publishes, deletes, changes accounts or spends money. Open a draft PR. The Owner approves those actions.

## Coding discipline

Source: gss-joryu-brain, references/17 §3. These rules apply to every AI session in this repo.

- Every changed line traces back to the task, issue or acceptance criterion you are working on. Nothing else goes in the diff.
- Do not reformat, rename, refactor or reword comments outside that scope, even where you would write it differently. Match the style already in the file.
- If you find unrelated dead code or a bug, write it in the PR description. Do not fix or delete it in the same PR.
- Clean up only what your own change left unused: imports, variables, functions.
- Add no feature, setting, parameter or abstraction that the task does not ask for. Prefer the shortest code a reviewer can read in one pass.
- Write your assumptions in the PR description and go on with the most likely reading. If the spec is wrong or missing, raise it as a change request or a question. Never let the code silently drift from the spec.
- Done means verified: name the test or check that proves the change, and run it before you report the task as done.
