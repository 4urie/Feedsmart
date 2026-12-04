# IT414 SwineSense deployment record

Windows compiles the current FeedSmart working tree, including the existing feeder UI edits. Ubuntu hosts the static release and the self-hosted Supabase stack. The operator reports 11 healthy containers, Kong on 127.0.0.1:8000 and an Nginx preview on 127.0.0.1:8081. The commands below use a separate loopback listener on 8082 through SSH so application sessions travel over an encrypted tunnel. Direct multi-client LAN access requires a trusted HTTPS endpoint.

## Evidence

- Windows release build passed. The deployment copy is `build/it414-local/web`. Its bundled `assets/.env` is empty. SHA-256 of main.dart.js is `38C27B83940A51DCA466C9CA9C00FE19DE62D9463CE23C7CC692EB387BFEC8E8`.
- Flutter tests on Windows reported 206 passed and 5 failed. These are automated tests, independent of the local Supabase acceptance tests.
- SSH connected to the host and authentication failed. Server inspection, export, restore, provisioning, transfer, Nginx activation and browser acceptance are **NOT RUN**.
- The app reads SUPABASE_URL and SUPABASE_ANON_KEY from compile-time defines or the dotenv asset. Nginx supplies the two local public values at that asset URL. The production dotenv file stays on Windows.

## Transfer from Windows PowerShell

Run from the repository root. OpenSSH can prompt privately for the Ubuntu password. Use a fresh release directory.

```powershell
$release = 'it414-' + (Get-Date -Format yyyyMMddHHmmss)
ssh swineadmin@192.168.1.62 "mkdir -p ~/releases/$release"
if ($LASTEXITCODE) { throw 'SSH failed' }
scp -r build/it414-local/web/. "swineadmin@192.168.1.62:releases/$release/"
if ($LASTEXITCODE) { throw 'Transfer failed' }
ssh swineadmin@192.168.1.62 "cd ~/releases/$release && sha256sum main.dart.js && test ! -s assets/.env"
```

## Local database

In an interactive Ubuntu SSH session, run the following discovery commands. Keep the actuators disconnected throughout. Confirm the Compose database service and inspect the local schema and extensions before importing. Existing application tables require reconciliation against the export.

```bash
cd ~/swinesense-supabase
docker compose ps
docker compose exec -T db psql -U postgres -d postgres -c '\dt public.*' -c '\dx'
```

For a read-only export use an authorized cloud database login and the session pooler details from the project's Connect panel. Run on Ubuntu, keeping the dump outside the served directories. The password prompt does not echo. Use a pg_dump client compatible with the cloud server. Inspect the export privately for embedded URLs, credentials, privileged functions, dependencies, policies and grants before applying it.

```bash
umask 077
read -rp 'Cloud session pooler hostname: ' cloudhost
read -rp 'Cloud database username: ' clouduser
docker compose exec -e PGSSLMODE=verify-full -e PGSSLROOTCERT=system -e PGOPTIONS='-c default_transaction_read_only=on' db pg_dump -W -h "$cloudhost" -p 5432 -U "$clouduser" -d postgres --schema=public --schema-only --no-owner --no-publications -f /tmp/it414-public.sql &&
docker compose cp db:/tmp/it414-public.sql ./it414-public.sql
```

For a verified empty local application schema, reconcile the existing public schema declaration in a reviewed copy, preserve grants, and check managed dependencies against the local version. Include any required custom storage policies separately. Keep production rows, cron jobs, external webhooks and device tokens out of the import. The repository's after_database_restore.sql restores the auth profile trigger and disables schedules. Inspect the Realtime publication against the client subscriptions. Stream the post-restore and sample pig/cage SQL through SSH from Windows after preparing the reviewed schema at the indicated path.

```powershell
Get-Content -Raw supabase/after_database_restore.sql,supabase/seed.sql | ssh swineadmin@192.168.1.62 'cd ~/swinesense-supabase && docker compose exec -T db psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 -1 -f /tmp/it414-public-reviewed.sql -f -'
```

Before that command, on Ubuntu stage the reviewed SQL and take a private local backup.

```bash
cd ~/swinesense-supabase
umask 077
docker compose exec -T db pg_dump -U postgres -Fc postgres > local-before-it414.dump &&
docker compose cp ./it414-public-reviewed.sql db:/tmp/it414-public-reviewed.sql
```

Use the local Auth admin interface to create confirmed demo users with unique passwords, then assign demo roles through the app's supported admin workflow. Verify the corresponding profile rows and role restrictions. Keep authentication secrets out of evidence. Verify the caretaker-invitations Edge Function is installed locally before testing invitations.

## Configure Ubuntu Nginx

Run after verifying the compiled checksum. Supply the release name printed by the Windows shell ($release). The browser configuration contains only the local anon key. The filter assumes the legacy ANON_KEY entry used by the Compose distribution.

```bash
cd ~/swinesense-supabase
read -rp 'Release directory name: ' release
test -f "$HOME/releases/$release/index.html" &&
sudo install -d "/var/www/swinesense/$release" &&
sudo cp -a "$HOME/releases/$release/." "/var/www/swinesense/$release/" &&
sudo chmod -R a+rX "/var/www/swinesense/$release" &&
sudo ln -sfn "/var/www/swinesense/$release" /var/www/swinesense/current
umask 077
awk '/^ANON_KEY=.+/ { sub(/^ANON_KEY=/,"SUPABASE_ANON_KEY="); print; found=1 } END { if (!found) exit 1; print "SUPABASE_URL=http://127.0.0.1:8082" }' .env > it414-browser.env &&
sudo install -m 644 it414-browser.env /etc/nginx/it414-browser.env
sudo tee /etc/nginx/sites-available/it414-swinesense >/dev/null <<'NGINX'
server {
    listen 127.0.0.1:8082;
    server_name localhost 127.0.0.1;
    root /var/www/swinesense/current;
    access_log off;
    location = /assets/.env {
        alias /etc/nginx/it414-browser.env;
        default_type text/plain;
        add_header Cache-Control "no-store";
    }
    location ^~ /auth/v1/admin { return 404; }
    location ~ ^/(auth/v1/|rest/v1/|storage/v1/|realtime/v1/|functions/v1/caretaker-invitations$) {
        proxy_pass http://127.0.0.1:8000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $it414_connection;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-Host $http_host;
        proxy_read_timeout 3600s;
    }
    location ~ ^/(auth|rest|storage|realtime|functions|pg|studio|analytics|meta)(/|$) { return 404; }
    location ~ /\. { return 404; }
    location / { try_files $uri $uri/ /index.html; }
}
NGINX
sudo tee /etc/nginx/conf.d/it414-upgrade.conf >/dev/null <<'NGINX'
map $http_upgrade $it414_connection {
    default upgrade;
    '' close;
}
NGINX
sudo ln -sfn /etc/nginx/sites-available/it414-swinesense /etc/nginx/sites-enabled/it414-swinesense
sudo nginx -t && sudo systemctl reload nginx
curl -fsSI http://127.0.0.1:8082/
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8082/auth/v1/admin/users
```

On Windows, keep the following process running and open http://127.0.0.1:8082 in a fresh browser profile. Configure the local Auth site URL and permitted callback URL to match that origin.

```powershell
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:8082:127.0.0.1:8082 swineadmin@192.168.1.62
```

## Browser acceptance record

All rows are **NOT RUN** pending SSH access and the local migration. Record the release hash, browser, timestamp and redacted evidence for each. Confirm writes using a second session or local database query because the app supports mock fallback.

| Feature | Acceptance evidence |
|---|---|
| Login, sessions and roles | Two demo roles sign in, refresh, sign out and encounter the expected restricted routes. Invitation uses the local function. |
| Cages, pigs and QR | Create a demo cage and pig, assign, edit weight, reopen via QR, archive and verify persisted records. |
| Dashboard and alerts | Insert a synthetic local sensor reading and stale heartbeat. Verify the reading, offline state, alert and Realtime update. |
| Feeding and analytics | View logs and totals from synthetic completed history. Save a disabled schedule. Verify zero enabled schedules and zero pending commands before and after. |
| Health and reminders | Create and complete a demo reminder, refresh and verify its persisted state and health history. |
| Settings and device setup | Verify role gating and form validation with no device submission. |
| Isolation | Browser network requests target local Supabase. Verify admin routes return 404 and protected records are inaccessible without the appropriate session. |

Physical operation is outside this deployment test. The server's actual schedule, queue and actuator state require operator verification.

