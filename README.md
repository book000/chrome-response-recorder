# chrome-response-recorder

Runs a visible Chromium (driven by Puppeteer) inside a Docker container and records the HTTP responses whose URLs match configurable regular expressions. For every matching response it saves the metadata and the raw body to disk. It can also record the browser console, log in to Twitter/X automatically, and export cookies. The browser is shown over VNC (noVNC in the browser), so you can operate it by hand, for example to log in.

## Quick start

1. Create a `.env` file next to `compose.yaml` (the compose file requires it, even if empty). Set `EXPORT_COOKIE_FILE_PATH` only if you enable the `ExportCookie` addon (see [Configuration](#configuration)).
2. Start the container:

   ```bash
   docker compose up --build
   ```

3. Open <http://localhost:8080> to see and control the browser through noVNC.

`compose.yaml` builds the image from the `Dockerfile` and mounts these host directories:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `./userdata` | `/userdata` | Chromium user data directory (profile, cookies, logins persist across restarts) |
| `./responses` | `/responses` | Recorded responses (see [Output](#output)) |
| `./downloads` | `/root/Downloads` | Browser downloads |
| `./extension` | `/extension` | Mounted read-only, but nothing in this repository loads it |

The sample `compose.yaml` binds port 8080 (noVNC) to the host's loopback interface. x11vnc listens on 5900 inside the container but runs without a password (`-nopw`); anyone with access to either service can control the browser and its saved sessions. For remote access, keep the loopback binding and use an authenticated, encrypted connection, such as an SSH tunnel:

```bash
ssh -L 8080:127.0.0.1:8080 user@remote-host
```

Authenticate to the remote host over SSH, then open <http://localhost:8080> on your local machine. Do not expose noVNC or x11vnc directly to a remote network.

`compose.yaml` also pins `STARTUP_URLS`, `TARGET_URL_REGEXS`, `VNC_SCREEN_SIZE` and `ACTIVE_ADDONS` under `environment:`, which takes precedence over `.env`. Remove or edit those keys in `compose.yaml` to use your own values. Its `ACTIVE_ADDONS: Twitter` matches no addon name (see [Addons](#addons)), so no addon is enabled until you set `TwitterLogin` and/or `ExportCookie`.

The `Docker` workflow builds the image with `book000/templates` and targets `ghcr.io/book000/chrome-response-recorder`.

The image compiles the TypeScript sources in a builder stage and runs the compiled JavaScript (`/app/dist/main.js`) with Node.js 26 copied from `node:26-alpine`. It contains production dependencies only, not the TypeScript sources, `tsx` or other development dependencies.

## Configuration

All settings are environment variables. The container sets `TZ=Asia/Tokyo`, `CHROMIUM_PATH`, `VNC_SCREEN_SIZE` and `DISPLAY=:1` itself.

| Variable | Default | Description |
| --- | --- | --- |
| `TARGET_URL_REGEXS` | (empty) | Regular expressions, separated by commas or newlines. Only responses whose URL matches one of them are recorded. Blank entries are ignored, and an invalid regex stops startup with an error. When empty, nothing is recorded. Because commas split the value, a regex cannot contain a comma |
| `STARTUP_URLS` | (empty) | Comma-separated URLs. The first opens in the initial tab, the others in new tabs |
| `VNC_SCREEN_SIZE` | `1024x768` | Screen size as `{width}x{height}`; also the window size and the default viewport |
| `VIEWPORT_WIDTH`, `VIEWPORT_HEIGHT` | screen size | Override the viewport size in pixels |
| `VNC_USER_DATA_DIR` | `/userdata` | Chromium user data directory |
| `CHROMIUM_PATH` | `/usr/bin/chromium-browser` | Chromium executable |
| `RESTART_INTERVAL_SECONDS` | `0` (disabled) | After this many seconds the process shuts the browser down and exits, and supervisord starts it again |
| `OPEN_DEVTOOLS` | `false` | `true` opens DevTools for every tab |
| `CONSOLE_LOG_DIR` | (unset) | Directory for browser console logs. When unset, console logging is skipped |
| `ACTIVE_ADDONS` | (empty) | Comma-separated addon names to enable, case-insensitive: `TwitterLogin`, `ExportCookie` |
| `TWITTER_USERNAME`, `TWITTER_PASSWORD`, `TWITTER_EMAIL_ADDRESS`, `TWITTER_OTP_SECRET` | (unset) | Credentials for the `TwitterLogin` addon. The email address and the OTP secret are used only when the login flow asks for them |
| `EXPORT_COOKIE_FILE_PATH` | (unset) | Output file of the `ExportCookie` addon. Required only when `ExportCookie` is enabled; startup throws if it is enabled without a non-empty path |

Example `.env`:

```env
EXPORT_COOKIE_FILE_PATH=/userdata/cookies.json
CONSOLE_LOG_DIR=/responses/console
ACTIVE_ADDONS=TwitterLogin
TWITTER_USERNAME=your-username
TWITTER_PASSWORD=your-password
```

Keep credentials in `.env` (git-ignored) and never commit them.

## Addons

| Name | Behavior |
| --- | --- |
| `TwitterLogin` | Polls the page URL every second. On `https://x.com/i/flow/login` it types the username, the email address (if asked), the password and an OTP code generated from `TWITTER_OTP_SECRET` (if asked). It depends on Twitter's current page markup and may break when that changes |
| `ExportCookie` | When registered on a page, writes all browser cookies to `EXPORT_COOKIE_FILE_PATH` as JSON |

## Output

### Responses

Saved under the fixed path `/responses` inside the container:

```
/responses/{domain}/{path}/{method}/{timestamp}/
├── detail.json   # url, status, statusText, response headers, timing, request method/headers/postData
└── data.raw      # response body (binary)
```

- `{path}` is the URL path without the leading slash, or `__root__` for an empty path. The query string is not part of the path.
- `{timestamp}` is `Date.now()` in milliseconds. If a directory for the same domain, path, method and millisecond already exists, a numeric suffix is added: `{timestamp}-1`, `{timestamp}-2`, and so on.
- CORS preflight (`OPTIONS`) requests are ignored.
- `detail.json` can contain cookies, authorization headers and request bodies, so treat the responses directory as sensitive.

### File permissions and log redaction

- Response files, console logs and the `ExportCookie` file are created with mode `0600`, and the directories the app creates for them with mode `0700`. A umask can only narrow these modes further.
- Files and directories that already exist keep their modes, for example a mounted `/responses` volume. The exception is the `ExportCookie` file, which is set to `0600` every time it is written. To tighten data recorded earlier, run `chmod -R go-rwx` on it yourself.
- Because of these modes, anything that reads the output as another user must be given access through ownership or group-aware mounts.
- Operational log lines (stdout and stderr) replace userinfo, sensitive query values and sensitive fragment values in URLs with `REDACTED`. `detail.json` and the console logs still contain full URLs, and error text from third-party libraries may still contain raw URLs.

### Console logs

When `CONSOLE_LOG_DIR` is set, each page's console messages, page errors, failed requests and `Runtime.consoleAPICalled` events are appended as JSON Lines to `{CONSOLE_LOG_DIR}/{domain}/{path}/{timestamp}.jsonl`. Each line has `timestamp`, `eventName` (`console`, `pageerror`, `requestfailed` or `consoleApiCalled`), `type`, `message` and `extra`. Here `{timestamp}` is when logging for the page started.

## Development

Requires the Node.js version in `.node-version` and pnpm (other package managers are rejected by `preinstall`).

```bash
pnpm install
pnpm test     # node:test via tsx
pnpm lint     # prettier --check, eslint and tsc --noEmit
pnpm fix      # prettier --write and eslint --fix
pnpm dev      # run src/main.ts with tsx watch
pnpm build    # compile src/ to dist/ with tsc
pnpm start    # run dist/main.js (run pnpm build first)
```

Running `pnpm start` outside the container needs a Chromium at `CHROMIUM_PATH`, a display, and writable `/responses` and `/userdata` directories.

## License

MIT
