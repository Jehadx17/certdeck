# CertDeck

Offline-first certification study app (Flutter Android app + Django REST backend with Claude features), plus a College side for invited students. Live at https://certdeck.mithaqstay.com.

**This repository is public.** Server addresses, tokens, student names and student content never go into tracked files. Private server notes are in the git-ignored `PRIVATE-OPS.md`; the deploy target is in the git-ignored `deploy/.host`.

**Specs:** `SPEC.md` (certifications), `COLLEGE.md` (college side), `DECISIONS.md` (design decisions), `docs/PROTOCOL.md` (app and backend contract). `README.md` has the full setup and release steps.

## Layout
- `app/` Flutter app: local SQLite, FSRS, study, exam and AI screens.
- `backend/` Django + DRF: accounts, sync, media, AI endpoints, college pipeline, FSRS optimizer.
- `deploy/` Dockerfile, Compose project, nginx block, `deploy.sh` (backend), `deploy-web.sh` (web app), `release-apk.sh` (app update).
- `content/certdeck-versions/` card batches and import scripts.

## Commands
- Backend tests: `cd backend && .venv/bin/python manage.py test`
- App: `cd app && flutter analyze --no-fatal-infos && flutter test`
- Deploy and app release: the `deploy` skill.

## Rules
- Never run a Gradle build and an emulator together; after a build, delete `app/build` and stop Gradle (the disk and memory are tight). Android builds need JDK 17 (`~/opt/jdk17`).
- Release APKs are arm64 only.
- Cards: every new card gets 2 rewritten versions plus per-answer notes; every question names its AWS service unless the service is the answer; no option may give the answer away by wording or length; rate importance on import.
- CertDeck and Darb are separate projects; never mix their code or content.
