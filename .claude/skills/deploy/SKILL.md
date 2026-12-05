---
name: deploy
description: Deploy CertDeck (backend, web app, or a new Android APK update) and check it is live. Use when the user says "deploy", "release the app", or a tested change must go live.
---

# Deploy CertDeck

This repo is public: do not write the server address into any tracked file or commit message. The scripts read it from the git-ignored `deploy/.host`. Private server notes: `PRIVATE-OPS.md`.

All three scripts ship from the laptop. Commit first: `deploy.sh` ships `HEAD`, not the working folder.

## Backend
1. `cd backend && .venv/bin/python manage.py test`
2. Commit and `git push origin main`.
3. `deploy/deploy.sh` (ships `backend docs deploy` by `git archive`, rebuilds, prints each service's status).
4. Verify: every service reads `Up`; `curl -s -o /dev/null -w '%{http_code}\n' https://certdeck.mithaqstay.com/` answers; then check the changed behaviour itself.

## Web app
`deploy/deploy-web.sh` (runs `flutter build web --release` and ships it). Verify by loading https://certdeck.mithaqstay.com.

## Android app update (forced update for every phone)
1. Bump `version:` in `app/pubspec.yaml`.
2. `cd app && flutter analyze --no-fatal-infos && flutter test`
3. Nothing else heavy running (no emulator). Build:
   ```bash
   export JAVA_HOME=~/opt/jdk17 ANDROID_HOME=~/Android/Sdk PATH=~/opt/jdk17/bin:$PATH
   cd app && flutter build apk --release --target-platform android-arm64
   ```
4. `deploy/release-apk.sh` (refuses if the APK's version code differs from pubspec; prints the manual install link).
5. Verify on the phone with the global `phone-test` skill: open the app online, it updates itself, data is kept.
6. Delete `app/build` and stop Gradle (`cd app/android && ./gradlew --stop`). Commit the version bump and push.

## iOS
No App Store. `app/build-ios.sh` runs on the macOS side with the iPhone on USB; it cannot be run or tested from here. Say so.
