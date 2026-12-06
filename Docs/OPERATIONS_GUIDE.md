# UFree operations guide

## Purpose

Use this guide to release a build, operate the TestFlight pilot, and understand the boundary between what is configured today and what is planned. It is written for the founder or release owner; engineering detail lives in the [engineering guide](ENGINEERING_GUIDE.md).

## Operating model

| Activity | Current path | Owner |
|---|---|---|
| Automated quality check | GitHub Actions **Quality Check** (`ci.yml`); jobs and triggers in the [engineering guide CI/CD map](ENGINEERING_GUIDE.md#cicd-map) | Engineering |
| TestFlight upload | Manual **Deploy to TestFlight** (`deploy.yml`); see [Release gate](#release-gate-testflight) | Release owner |
| Firestore rules, indexes, hosting | Auto on `main` when those paths change (`firebase-deploy.yml`); or local `firebase deploy --only …` | Engineering |
| App Check enforcement | Firebase Console → App Check → Firestore. Enforce only after a TestFlight device shows verified App Attest requests. | Engineering |

Internal Firebase App Distribution (`fastlane alpha`) was removed. TestFlight is the only internal distribution path.

## Release gate (TestFlight)

Deploy cannot skip quality. The flow is:

1. Land the commit on `main` (a push, not only a PR merge SHA that never ran integration).
2. Wait for **Quality Check** on that exact SHA from a **`push` event** to finish green: **Firestore Rules**, **Unit Tests**, **UI Tests**, **SwiftLint**, and **Emulator Integration**. **UI Emulator** (Layer B) joins this name-check after it is green for a week — see the [testing guide BVT map](TESTING_GUIDE.md#ui-tests-bvt-automation). PR-only green cannot unlock TestFlight.
3. Trigger **Deploy to TestFlight** (workflow_dispatch, `main` only). The workflow refuses to ship if there is no successful main-push CI that name-checks all five jobs, required secrets are absent, or the ref is not `main`.
4. `fastlane beta` runs the unit suite again, then signs, builds, and uploads to TestFlight.

Pinned toolchain: **Xcode 26.6** on `macos-26`, simulator **iPhone 17 Pro**, Ruby from tracked `.ruby-version` (`3.3.0`).

## Founder launch checklist (Spark)

Complete before recruiting TestFlight pairs:

1. **Rules / indexes live** — merge to `main` so `firebase-deploy.yml` runs, or `npm --prefix firebase-tests test` then `firebase deploy --only firestore:rules,firestore:indexes`.
2. **Sign in with Apple** — enable the capability in Apple Developer for the App ID; enable the Apple provider in Firebase Console → Authentication.
3. **App Attest** — in [Apple Developer → Identifiers](https://developer.apple.com/account/resources/identifiers/list), open `com.khangvu.UFree` and enable **App Attest**. The App Store Connect API cannot turn this on (`APP_ATTEST` is not an accepted capability type). Then regenerate the App Store profile with `bundle exec fastlane match appstore --force`. The `beta` lane uses a read-only profile, so it will not pick up the capability until this runs. Release builds set `com.apple.developer.devicecheck.appattest-environment` to `production`. Do not upload a TestFlight build until that profile includes the entitlement, or codesign fails.
4. **App Check** — register each Simulator/DEBUG token (Xcode console) under Firebase Console → App Check → Manage debug tokens. On a TestFlight device, confirm Firestore metrics show **verified** requests, then **Enforce** App Check for **Firestore**. If a phone stops loading, switch enforcement back off. Unenforced is safe for a small family pilot.
5. **Push stays off** — no APNs / FCM until Phase 7 (Blaze). In-app inbox works only while the app is foregrounded. Tell every tester that a nudge appears only after they open UFree.

Validation of the flow itself happens in [Before recruiting people](#before-recruiting-people) below.

Public App Store submission, after the pilot decision rule is met, follows [the submission checklist](SUBMISSION_CHECKLIST.md). Push notifications stay behind [the Phase 7 gate](PHASE7_PUSH_GATE.md).

## Release commands

Run commands from the repository root. Use `bundle exec` so the checked-in Fastlane version is used.

```bash
bundle exec fastlane tests        # unit-test validation (iPhone 17 Pro + coverage)
bundle exec fastlane beta         # TestFlight upload (always runs tests first)
bundle exec fastlane sync_certs   # refresh or create signing material when needed
```

## TestFlight release checklist

1. Confirm the [release gate](#release-gate-testflight) is satisfied for the intended commit.
2. Run Layer A + B. Then complete the leftover [manual smoke](TESTING_GUIDE.md#3-manual-release-smoke-test) (Sign in with Apple, camera QR, Apple re-auth, consoles).
3. Verify the marketing version in Xcode if it needs to change; Fastlane only increments the build number.
4. Trigger **Deploy to TestFlight** in GitHub Actions, or run `bundle exec fastlane beta` with the required local credentials.
5. Wait for Apple to process the build, then complete any TestFlight approval and tester-group actions in App Store Connect.
6. Monitor Crashlytics and the pilot feedback after distribution.

Do not promise that a TestFlight upload immediately reaches external testers: Apple processing and any App Store Connect approval remain manual steps.

## TestFlight dyad pilot

### Before recruiting people

1. Complete the [founder launch checklist](#founder-launch-checklist-spark) above: rules and indexes deployed, Sign in with Apple enabled, App Attest capability on the App ID, App Check verified on a device before enforcement, push confirmed off.
2. Walk the loop on two debug simulators with User 1 / 2 / 3 (anonymous Auth; SiwA is the device/TestFlight path), or rely on Layer B. Keep both apps foregrounded — background push is Phase 7. `./Scripts/run_dual_sim_bvt.sh` is an optional local two-simulator run, not CI.
3. Confirm Settings → Delete Account completes on a SiwA account (re-auth sheet → cloud wipe including peers’ friendIds → signed out). Layer B covers the DEBUG-persona wipe, not the Apple sheet.
4. Build and distribute through TestFlight only after the uncoached flow works.

### Family pilot

Family joins through an **external** TestFlight group named Family, not as App Store Connect users.

1. After **Deploy to TestFlight**, create the Family group, fill in Test Information, add the build, and submit it for Beta App Review. The first external build takes about a day.
2. When Apple approves it, turn on the **public link**. Put that URL in `public/index.html` (the `TESTFLIGHT_PUBLIC_URL` note) and push so Firebase Hosting updates the invite fallback page.
3. Do a founder smoke on one iPhone first (Sign in with Apple, Crashlytics, Analytics, App Check verified, invite link opens the app). Then walk [section 5](TESTING_GUIDE.md#5-two-person-pilot-smoke) with one family member, both apps in the foreground, including camera QR and Delete Account.
4. Enforce App Check only after that pair still works and metrics show verified requests.
5. Send the public link with one message: “Install TestFlight, open this link, sign in with Apple, invite each other, mark the weekend free, and nudge a day. There are no push notifications yet, so open UFree to see nudges.” Do not coach after that.

### Recruiting and measuring

- Start with 2–3 friend pairs who already spend time together.
- Give one instruction: “Invite each other, mark the weekend free, and nudge a day.”
- Do not coach them through the product after that instruction.
- Expand to 5–10-person clusters only after initial pairs complete the loop.

| Pair | Connected | Both marked free | Nudge and reply | Reopened Friday | Notes |
|---|---|---|---|---|---|
| 1 | | | | | |
| 2 | | | | | |
| 3 | | | | | |

The pilot passes only when the [decision rule](PRODUCT_OVERVIEW.md#decision-rule) in the product overview is met; that document is the canonical statement of the threshold.

## Firebase deployment (rules / indexes / hosting)

Spark-tier only: `firebase-deploy.yml` deploys `firestore:rules`, `firestore:indexes`, and `hosting` (AASA). It does **not** deploy Cloud Functions: the repository has `functions/index.js` with push-notification and weekend-digest code, but no Functions source is configured in `firebase.json`. Background / killed-app push and FCM stay deferred to Phase 7 (Blaze) — the app does not link Firebase Messaging or register for APNs on Spark. Do not deploy Functions or enable billing until the team deliberately accepts the required Firebase plan and adds a reviewed Functions deployment configuration.

### CI secret setup

1. Locally: `firebase login:ci` (Firebase CLI signed in as a project owner/editor).
2. Copy the printed token into GitHub → Settings → Secrets and variables → Actions as **`FIREBASE_TOKEN`**.
3. Project id used by the workflow: `ufree-313a2` (same as local `.firebaserc`).

On every push to `main` that touches `firestore.rules`, `firestore.indexes.json`, `public/`, or `firebase.json`, the workflow runs `firebase-tests` then deploys. Manual re-run: workflow_dispatch on **Deploy Firebase Rules & Hosting**.

### Rollback

1. `git revert` the bad commit on `main` (or restore the last known-good rules/indexes/hosting files) and push.
2. [`.github/workflows/firebase-deploy.yml`](../.github/workflows/firebase-deploy.yml) re-runs on the reverted paths and restores production.
3. If CI cannot run, deploy the known-good tree manually: `firebase deploy --only firestore:rules,firestore:indexes,hosting`.

## Monitoring and incident response

- **Crashes:** Firebase Crashlytics for release builds.
- **Product behavior:** Firebase Analytics events for onboarding, connection, availability, nudge/reply, and reopening milestones.
- **Build, signing, or Firebase failures:** [Troubleshooting runbook](TROUBLESHOOTING_RUNBOOK.md).

## Security and access

Keep credentials in secret stores, not in the repository.

| Secret | Used by |
|---|---|
| `GOOGLE_SERVICE_INFO_PLIST` | `ci.yml`, `deploy.yml` (base64 plist) |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_CONTENT` (or legacy `ASC_KEY`) | `deploy.yml` / Fastlane |
| `MATCH_PASSWORD`, `SSH_PRIVATE_KEY` | Match certs (Bitbucket) |
| `FIREBASE_TOKEN` | `firebase-deploy.yml` |

Review exact names in `fastlane/Fastfile` and `.github/workflows/` whenever automation changes.
