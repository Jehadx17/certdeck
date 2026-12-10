---
name: prod
description: Read CertDeck production data and logs (Postgres in certdeck-certdeck-db-1, Django shell in certdeck-certdeck-api-1, logs of api, batches, college and optimizer). Use for any question about real accounts, AI calls, docs or errors on certdeck.mithaqstay.com, because the local database is not the live one.
---

# CertDeck production, read-only

This repo is public: never write the server address into a tracked file or commit message. Commands below read it from
the git-ignored `deploy/.host`; run them from the repo root. The server is shared with other projects: touch only the
`certdeck-certdeck-*` containers and `/opt/certdeck`.

Database (`PGOPTIONS` makes the session read-only, so a stray write fails):
```bash
ssh "$(cat deploy/.host)" 'docker exec -i -e PGOPTIONS="-c default_transaction_read_only=on" certdeck-certdeck-db-1 sh -c "psql -U \$POSTGRES_USER -d \$POSTGRES_DB -At -P pager=off"' <<'SQL'
select count(*) from core_account;
SQL
```

Django shell (print `START` first and cut everything before it):
```bash
ssh "$(cat deploy/.host)" 'docker exec -i certdeck-certdeck-api-1 python manage.py shell 2>&1' <<'PY' | sed '1,/^START/d'
print("START")
from core.models import Account, AiCall, Counter, Doc, Media, Token
print(AiCall.objects.count())
PY
```

- Tables: `core_account`, `core_aicall`, `core_counter`, `core_doc`, `core_media`, `core_token`. Times are UTC
  (database and Django); Riyadh is UTC+3.
- Status: `ssh "$(cat deploy/.host)" 'cd /opt/certdeck/src/deploy && docker compose --env-file /opt/certdeck/.env ps --format "{{.Service}}: {{.Status}}"'`.
  Logs: `ssh "$(cat deploy/.host)" 'docker logs --since 1h certdeck-certdeck-api-1 2>&1 | tail -100'`, and the same for
  `-batches-1`, `-college-1`, `-optimizer-1`. Site: https://certdeck.mithaqstay.com.
- Reads only. Never print `/opt/certdeck/.env`, tokens or keys. Keep students' details (names, emails, their
  content) out of the chat: count and aggregate, or show ids. A write needs the user's request.
