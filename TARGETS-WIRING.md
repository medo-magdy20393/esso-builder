# Production targets — wiring checklist (T12)

The app ships with `productionTargetsWired = false` in
`lib/domain/approved_targets_wiring.dart`. Flip it to `true` only after every
value below is filled from real evidence — never from memory or a guess.

| Value | Where it comes from |
|---|---|
| Hosting account owner login | The account that hosts the repos (working account or `eslammagdy2020` after migration) |
| stepshot repoId | GitHub API `GET /repos/{owner}/stepshot` → `id` (T01 handoff evidence) |
| apk-gallery repoId | GitHub API `GET /repos/{owner}/apk-gallery` → `id` (T02 handoff evidence) |
| apk-gallery cert SHA-256 | The PUBLIC fingerprint recorded in G0.3 (owner's `keytool -list -v` output) |
| Workflow paths | stepshot: `.github/workflows/build-windows.yml` (T01); apk-gallery: `.github/workflows/build-android-release.yml` (T04) |

Before real use, G0.4's dispatch proof must also be recorded for BOTH targets
(the fine-grained PAT dispatches each workflow once, from the phone, per the
Phase 0 checklist).

After wiring: `main.dart` already prefers the production registry when the
flag is true; run the full CI (analyze + tests) before shipping the build.
