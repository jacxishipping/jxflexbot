# Flexbot cloud worker

An always-on Node.js service that keeps polling Amazon Flex for blocks when the phone is locked or the Flexbot app is closed. Flexbot pairs with it from **Settings → Cloud worker** and syncs status back to the app.

## What it does

- Holds the Flex session, filters and warehouse selection encrypted at rest (AES-256-GCM in `WORKER_DATA_DIR`, default `/data`).
- Stores only a salted hash of the pairing token; every API request uses `Authorization: Bearer <token>`.
- Polls Flex on the configured interval, matches offers with the same rules as the app, accepts the first match, and sends Telegram alerts if Telegram is linked.
- Honors the weekly weekday/weekend scanning windows and quiet hours, snoozes for 15/30/60 minutes, and sends daily and weekly Telegram summaries at the configured times.
- Refreshes the Amazon access token with the refresh token on 401 responses.
- Persists pause state, daily scan and earnings counters, offer history, accepted blocks and accepted offer ids so scanning resumes after network drops or restarts.
- Handles network errors with backoff and keeps the session alive; when Amazon asks for verification or the session expires, it reports that state to the app.

## Run it

Requires Node.js 20 or newer. There are no npm dependencies.

```bash
cd worker
npm start
```

Or with Docker:

```bash
docker build -t flexbot-worker ./worker
docker run -d --name flexbot-worker \
  -p 8080:8080 \
  -v flexbot-worker-data:/data \
  flexbot-worker
```

Set `PORT` if the host provides one. Set `WORKER_DATA_DIR` to the mounted persistent disk path.

Deploy the `worker/` folder to any always-on Node.js host that provides a public HTTPS URL and persistent storage (for example Render's Docker service with a disk at `/data`, Fly.io with a volume, Railway, or a small VPS). Once it is running, open Flexbot → Settings → Cloud worker, paste the `https://…` URL, and tap **Connect worker**.

## API

| Method | Path | Auth | Purpose |
| --- | --- | --- | --- |
| `GET` | `/health` | none | Liveness check |
| `POST` | `/v1/pair` | none (or existing token to re-pair) | Pair the app, send session, filters, warehouses and Telegram config |
| `GET` | `/v1/status` | Bearer | Worker heartbeat, last scan, scans today and state |
| `PUT` | `/v1/config` | Bearer | Sync filters, warehouses, session or Telegram settings |
| `POST` | `/v1/pause` | Bearer | Pause immediately |
| `POST` | `/v1/resume` | Bearer | Resume scanning and clear any snooze |
| `POST` | `/v1/snooze` | Bearer | Pause scanning for 15, 30 or 60 minutes |
| `GET` | `/v1/activity` | Bearer | Offer history and its revision |
| `DELETE` | `/v1/activity` | Bearer | Clear offer history and daily activity stats |
| `DELETE` | `/v1/pair` | Bearer | Disconnect the app and clear the stored session |

## Tests

```bash
cd worker
npm test
```
