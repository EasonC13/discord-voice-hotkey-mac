# Private speech endpoint

## App contract

Base URL defaults to `http://100.81.16.55:18778` and is editable in **Transcription Server URL…**. HTTP is permitted only for literal Tailscale IPv4 addresses (`100.64.0.0/10`); other hosts require HTTPS. Userinfo, queries, fragments and non-root paths are rejected. Redirects, cookies, proxy settings and ambient HTTP credentials are disabled. The client has bounded audio/response sizes, a resource deadline and safe user-facing errors. It never sends prompts, chat context, or subscription credentials.

- `GET /health`: owner-only readiness metadata; not a successful recognition claim.
- `POST /v1/audio/transcriptions`: **raw audio bytes**, not OpenAI multipart. `Content-Length` is required, maximum 25 MiB, no chunked transfer encoding. MIME types: `audio/mp4`, `audio/ogg`, `audio/wav`, `audio/mpeg`.
- HTTP 200 JSON: `{"text":"…","provider":"codex_subscription","fallback":false}`.
- Errors: 403 unauthorized tailnet identity, 413 empty/oversized input, 415 unsupported MIME, 429 busy (manual retry only), 503 recognition unavailable. Error bodies contain neither upstream errors nor transcripts.

An HTTPS replacement must implement this exact raw-audio contract. An arbitrary OpenAI-compatible multipart API is not a drop-in replacement.

## Identity and exposure boundary

`deploy/private_speech_endpoint.py` runs on the Tailscale host. It refuses wildcard, public-IP and loopback production binds; an explicit tailnet IPv4 address is required. The host daemon's `tailscale whois --json` result for the TCP peer must identify the configured owner's exact login. Tagged devices and unknown/other users are denied. HTTP-supplied identity headers are ignored. This is an application-level owner check **in addition to** existing tailnet access policy; it does not claim the administrator's ACL was changed or exhaustively audited.

No client bearer token is needed, so there is no API secret to distribute or store in Keychain. A Mac connected under a different Tailscale account (even if it can reach the port) will receive 403. Do not bypass this by trusting headers, weakening the owner check, exposing the listener publicly or enabling Funnel. The default IP is intentionally public source metadata, not a credential. Other public-app users must provide their own authorized deployment.

HTTP traffic between Tailscale peers is encrypted by Tailscale, not HTTPS. The host/container bind mount and local docker control channel are trusted administrator boundaries. Processes on the same trusted host can originate connections using its own tailnet identity; this is not isolation from a compromised host or its administrators.

## Provider and deployment ownership

Operator configuration stays **outside this public repository and all release packages**. Required keys:

```
bind, port, owner,
host_intake, container_intake, container,
python, helper, credential_label
```

The production service is a dedicated lingering host-user systemd unit, `voice-hotkey-speech.service`. It invokes the existing credential-owning helper inside its existing container with `docker exec --user clawd`. OAuth remains in that helper's managed store and refresh path. Nothing is copied into the app or service configuration. The source is persistent through the existing workspace bind mount. The host unit auto-restarts on failure and is enabled for reboot; actual reboot recovery has not been exercised. The service depends on the existing owning container being running; it does not restart that shared container or gateway.

Each request uses a private temporary intake directory deleted after recognition. Only one recognition request is admitted at a time; connection handlers are bounded. Audio reads have a wall deadline. The existing helper owns a separate locked credential-refresh budget and a hard 45-second upstream HTTP deadline; the API wrapper also bounds its docker client wait. Killing a docker client is **not** claimed to kill an in-container helper. There is no paid Platform API, local Whisper, GPU, or alternate-account fallback. The undocumented upstream request's `model=whisper-1` is not proof of actual backend model identity; availability, retention and quota accounting are not guaranteed.

To operate the dedicated service, use the actual host user's systemd context, not an unrelated container's `systemctl --user`. Read back the exact unit, listener and `/health`; recognition acceptance additionally requires real non-sensitive audio through HTTP. Do not change shared Tailscale Serve handlers, nginx, gateway settings or other profiles to manage this service.

## Client delivery and recovery

The shortcut that **stops** recording chooses attachment versus text. Transcription releases microphone admission before network work. Automatic text delivery requires a still-valid Accessibility input lease and the latest recording generation. Starting another recording, changing focus/window/input/text/selection, or observed web navigation/layout invalidates authority. Missing Accessibility evidence requires explicit Copy. No PID fallback, app reactivation or Return exists on the transcript path.

The app preserves audio in private Application Support recovery storage on network failure. Manual Retry never reacquires an old input lease and always produces explicit Copy recovery. Transcripts are memory-only and are never logged. Even a posted automatic text paste retains Copy recovery because keyboard-event posting is not consumption evidence. Copy/Discard removes the recovery audio; quitting keeps audio but not the in-memory transcript.

## Verification boundaries

- Native XCTest covers URL restrictions and the four start/stop shortcut combinations alongside existing cancellation and clipboard regressions.
- Python local HTTP tests exercise owner denial, MIME/length policy, busy rejection and real request/response serialization using synthetic identities.
- `tests/packaged_speech_http.py` runs the **installed DMG executable's real URLSession adapter** against a runner-local fixture. It tests success, HTTP failure, empty text, refused redirects and exact audio bytes without live credentials or user recordings.
- The deployed service was separately exercised with FFmpeg/libflite synthetic spoken audio and a real HTTP client. That does not prove a physical Mac microphone, Accessibility permissions, actual desktop focus notifications or third-party paste consumption. Those remain device acceptance checks.

The server source is distributed as source only; deployment configuration, intake directories, managed OAuth stores, original user audio and transcripts are not bundled in the DMG.
