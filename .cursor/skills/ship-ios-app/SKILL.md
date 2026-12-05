---
name: ship-ios-app
description: Ship an iOS app to TestFlight or the App Store. Checks readiness, archives and uploads with an App Store Connect API key (no 2FA), writes the listing and submits for review. Names the few steps Apple only lets a human do — never fakes the deploy.
---
Ship an iOS app to TestFlight / App Store. The user's project should
already build clean for the iOS simulator before this skill fires; if
it doesn't, fix that first.

The whole pipeline is automated with an App Store Connect API key, so
nothing here waits on a 2FA prompt. It comes in two forms — use
whichever you have:
- Tools (LingCode's own agent): `diagnose`, `set_asc_api_key`,
  `archive_and_upload_testflight`, `get_deploy_status`, `share_testflight_build`,
  `generate_privacy_policy`, `submit_to_app_store`, `get_submit_status`.
- The `lingcode` CLI from a shell (any agent, CI): `lingcode ship`
  (preflight → archive → upload), `lingcode submit` (listing,
  export compliance, `--review`), `lingcode screenshots --build`.
  Add `--json` for machine-readable progress.

## Phase 0 — Ground truth (do not skip)

Establish what the user actually needs. Many "can't deploy" tickets are
conflating these tiers:

|  Goal                                  | Apple ID | Developer Program $99/yr |
|----------------------------------------|----------|--------------------------|
| iOS simulator                          | no       | no                       |
| Install on own iPhone (7-day expiry)   | yes      | free Apple ID OK         |
| Permanent install, TestFlight, App Store | yes    | yes                      |

For TestFlight or the App Store, check readiness FIRST: `diagnose` with
intent `ship_ios_testflight`, or the preflight `lingcode ship` runs
before archiving. It reports the API key, signing certificate, last
build and a submission audit. Only ask the user about what it lists
as blocked.

## Phase 1 — Configure signing in the project

Edit project.yml (if xcodegen) or the .pbxproj directly:
- `CODE_SIGN_STYLE: Automatic`
- `DEVELOPMENT_TEAM: <10-char team ID>` (from
  developer.apple.com/account → Membership)
- `PRODUCT_BUNDLE_IDENTIFIER` must be globally unique on App Store Connect

Run `xcodegen generate` if project.yml changed.

## Phase 2 — The steps only the user can do

Apple's API refuses these, so no tool can do them. Ask for exactly the
ones `diagnose` reports missing, one at a time, with the link:
- Apple Developer Program enrollment ($99/yr) — developer.apple.com.
- An App Store Connect API key (App Manager role) —
  appstoreconnect.apple.com/access/api → Keys. The .p8 downloads ONCE.
  Save it with `set_asc_api_key` (key id, issuer id, team id, p8 path)
  or LingCode's App Store Connect settings — the CLI reads those too,
  or ASC_KEY_ID / ASC_ISSUER_ID / ASC_TEAM_ID / ASC_P8_PATH. Never paste
  the key into chat or commit it.
- The app record — the API rejects creating apps. Xcode can
  (Distribute App → TestFlight Internal Only offers to register it), or
  appstoreconnect.apple.com → My Apps → + → New App.
- For App Store review only: App Privacy answers and Age Rating in
  the App Store Connect website. `submit_for_review` fails without them.

A version-2+ release needs none of these again.

## Phase 3 — Archive and upload

Only once readiness shows no blockers: `archive_and_upload_testflight`
(then poll `get_deploy_status`), or `lingcode ship` (add `--auto-bump`
if this build number was already uploaded). Report what it actually
says. Failures are almost always signing — see Phase 1.

Apple then processes the build for 5–30 minutes. TestFlight testers can
install it once processing finishes; that needs no metadata.

To let anyone install it through a public link, run
`share_testflight_build` (or `lingcode testflight`) once processing
finishes. If it returns needs_input, ask the user those questions and
call again. The first external build waits for Beta App Review
(usually under a day) before the link accepts testers; say so.

## Phase 4 — Listing and submission

Apple requires a public privacy-policy URL. If the app has none:
`generate_privacy_policy` → `deploy_app` on its output → pass the URL
as `privacy_policy_url`.

Write the listing and submit: `submit_to_app_store` with the listing
(description, keywords, support URL, …) and `submit_for_review=true`,
or `lingcode submit --generate --review --wait 30` (writes the copy
from the app's source into AppStoreConnect_Generated.txt — show it to
the user). Either attaches the newest processed build and sets export
compliance. A build still processing is not found yet; `--wait` or a
retry covers that.

SCREENSHOTS: ask the user whether the screenshots show the current
build BEFORE anything submits for review. The tool enforces this — its
first call returns the screenshots and whether the UI changed, and
submits only when called again with `screenshots_confirmed=true`
after they say yes. With the CLI, ask before adding `--review`. If not: `lingcode screenshots --build`, then
`lingcode submit --screenshots <dir>`. App Store Connect copies each
version's screenshots onto the next, and App Review rejects ones that
show an older design (Guideline 2.3.3, about two days lost).

Poll `get_submit_status` (or read the CLI's output). Done means the
version is "Waiting for Review" — say that, not "shipped". Review itself takes Apple a day or
more.

## Common traps to flag preemptively

- "No account for team X" → wrong Apple ID signed in
- "No matching provisioning profiles found" → toggle Automatic signing off
  and on; or the cert was revoked
- Bundle ID rejected as taken → bundle IDs are globally unique; suggest a
  more-specific reverse-DNS prefix
- `errSecInternalComponent` → terminal lacks Full Disk Access; run from
  Terminal.app or grant FDA to the current shell host

## What you must never do

- Don't pretend to deploy. Report what `get_deploy_status` and
  `get_submit_status` or the CLI actually report; an exit code is not a
  live build.
- Don't set `screenshots_confirmed=true` on the user's behalf.
- Don't auto-commit secrets. A team ID is fine to commit; `.p8` API
  keys are not.
