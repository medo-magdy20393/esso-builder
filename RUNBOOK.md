# Esso Builder — owner runbook (T13)

One page: setup, daily operation, and what stays on the PC.

## Prerequisites (Phase 0 evidence)

- G0.1: repos public, default branch `main` (working account or `eslammagdy2020`).
- G0.2: applicationIds locked — `com.eslam.apkgallery`, `com.eslam.ghbuilder`.
- G0.3: keystores + `release` environments (below). G0.4: fine-grained PAT.
- G0.5: first-install rehearsal on the Poco X3 Pro.

## Signing setup (PC only — never on the phone, never in chat)

For EACH app (apk-gallery and Esso Builder), on your PC:

```bat
keytool -genkeypair -v -keystore <app>-release.jks -alias <app> -keyalg RSA -keysize 2048 -validity 10000
```

1. Back the keystore up in **two** places; prove one restore with
   `keytool -list -v -keystore <copy>`.
2. Record the **public** SHA-256 fingerprint (`keytool -list -v`, `SHA256:` line).
3. In each GitHub repo: Settings → Environments → `release`:
   - Deployment branches: only `main`. Required reviewers: disabled.
     **Prevent self-reviews: OFF.**
   - Secrets: `ANDROID_KEYSTORE_B64` (base64 of the .jks), `ANDROID_KEYSTORE_PASSWORD`,
     `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
   - Variable: `EXPECTED_CERT_SHA256` = the fingerprint from step 2.
4. apk-gallery details: see `SIGNING-SETUP.md` in that repo (same pattern).

## Token (G0.4)

Fine-grained PAT on the hosting account: repositories = only the build repos;
permissions: Actions **Read and write**, Contents **Read**, Metadata **Read**;
expiry 90 days. Paste it into the app via Settings → Paste (the clipboard is
cleared automatically). Rotation: create the new token, then in the app use
"Rotate token" — same account only; the old token can then be revoked.

## Daily operation (from the phone)

1. Settings shows the signed-in account. Pick the repository (only approved
   targets are selectable).
2. Home → target card → toggle "Publish release" if wanted → **Dispatch build**
   → confirm. If the result says "may or may not have started", do NOT dispatch
   again — tap "Check now" until the run appears.
3. Open the run: watch jobs/steps; a yellow banner means the run waits for an
   environment approval on GitHub (approve in the browser).
4. Outputs → download the artifact/release asset → **Verify** → only verified
   outputs can be installed (APK) or exported (Windows ZIP).
5. Install/Update runs the system installer; updates keep app data.

## Windows output

The StepShot ZIP is unsigned: on Windows, SmartScreen will warn on first run
("Windows protected your PC" → More info → Run anyway). That is expected for a
personal unsigned build.

## What stays PC-only

Publishing source code and workflow changes, all signing setup, keystore
backups, and PAT creation/rotation policy. The phone never sees a keystore.

## Troubleshooting

- Dispatch 403: the PAT lacks Actions write, or it expired — rotate it.
- Run stuck at "Waiting": approve the `release` environment on GitHub.
- Verify fails after download: the staged bytes are deleted automatically;
  re-download and verify again. A signer mismatch means the wrong keystore is
  in the environment secrets — stop and check on the PC.
- Log tail missing: job logs expire; the app falls back to whole-run logs.
