<div align="center">

[![Password Pusher](https://pwpush.fra1.cdn.digitaloceanspaces.com/branding/logos/horizontal-logo-small.png)](https://pwpush.com/)

**Share passwords, text, files & URLs securely with self-deleting links and full audit logs.**

[![Try it free](https://img.shields.io/badge/Try_it_free-pwpush.com-0ea5e9?style=for-the-badge)](https://pwpush.com)
[![Documentation](https://img.shields.io/badge/Docs-docs.pwpush.com-64748b?style=for-the-badge)](https://docs.pwpush.com)

[![Docker pulls](https://img.shields.io/docker/pulls/pglombardo/pwpush)](https://hub.docker.com/r/pglombardo/pwpush)
[![Docker pulls](https://img.shields.io/docker/pulls/pglombardo/pwpush-ephemeral)](https://hub.docker.com/r/pglombardo/pwpush-ephemeral)
[![License](https://img.shields.io/github/license/pglombardo/PasswordPusher)](https://github.com/pglombardo/PasswordPusher/blob/master/LICENSE)

[![GitHub stars](https://img.shields.io/github/stars/pglombardo/PasswordPusher)](https://github.com/pglombardo/PasswordPusher)

</div>

---

**v2.0 is released.** If you already self-host, see the **[upgrade guide](UPGRADE-2.0.md)** for migration notes and configuration changes.

---

## What is Password Pusher?

**Password Pusher** is an open source web app for sharing sensitive information safely. You push a password, note, file, or URL; the recipient gets a one-time link that expires after a set number of views and/or time. It supports file uploads up to 100GB. No more sending secrets over chat or email—encrypted, auditable, and auto-self-destruct.

Use the [hosted service](https://pwpush.com) or run your own instance with Docker in minutes.

---

## Why Password Pusher?

| | |
|---|---|
| **🔒 Secure by default** | Encrypted storage, optional passphrase, expiry by views and/or time. Sensitive data is removed entirely once expired. |
| **📦 Large file uploads** | Supports file uploads up to 100GB, with progress, pause/resume, and automatic cleanup. See [Large file uploads](#large-file-uploads). |
| **📋 Full audit trail** | See when links were created, viewed, and by whom (with logins). |
| **🏠 Self-host or use hosted** | Use [pwpush.com](https://pwpush.com) or deploy your own—Docker, Kubernetes, [Helm](https://github.com/apnotic/pwpush-helm), or [one-click cloud](#one-click-deploy). Helm chart: [apnotic/pwpush-helm](https://github.com/apnotic/pwpush-helm). Docs: [self-hosted Kubernetes](https://docs.pwpush.com/docs/self-hosted-kubernetes/). |
| **🌐 Ready for teams** | 31 languages, light/dark theme, JSON API, [official CLI & Chrome Extension](#tools--extensions), and [many integrations](https://docs.pwpush.com/docs/3rd-party-tools/). |

---

## Financial Supporters

A heartfelt thank you to the companies and individuals who help keep Password Pusher running. Their support goes toward hosting, maintenance, support and continued development.

| Supporter | |
|---|---|
| [<img width="392" height="134" alt="SerpApi" src="https://github.com/user-attachments/assets/f4c7369f-d56c-437f-8cb6-dd08c2129ed8" />](https://serpapi.com/?utm_source=pwpush) | SerpApi is the world’s leading provider of search data, pioneering APIs that turn search engine results into structured, developer-ready information. |
| [WMACCESS](https://www.wmaccess.com/) |  Provides securities information and tax-relevant financial data, including securities master data and income data for comprehensive tax reporting. |

A special thank you as well to every customer who [subscribed to a plan on pwpush.com](https://eu.pwpush.com/pricing) or purchased [Self-Hosted Pro](https://eu.pwpush.com/self-hosted-pricing) — your support directly funds the ongoing development of Password Pusher.

Interested in supporting Password Pusher? Reach out at [support@pwpush.com](mailto:support@pwpush.com).

---

## Features

### Security & privacy

- **Encrypted at rest** — Sensitive data is stored encrypted and deleted when expired.
- **Expiry controls** — Limit by number of views and/or time; links can require a passphrase.
- **Hashed API tokens** — API tokens are stored as SHA-256 digests, not plaintext. Existing tokens keep working after upgrade.
- **Two-factor authentication (MFA)** — TOTP (authenticator apps) with backup codes; admins can require MFA instance-wide with `PWP__REQUIRE_MFA=true`.
- **Audit logging** — Track what was shared and who viewed it (with optional logins).
- **Unbranded delivery page** — No logos, superfluous text or unrelated links to confuse push recipients.

### Self-host & customize

- **One-command deploy** — Docker Compose with automatic SSL/TLS
- **One-click cloud deploy** — Managed hosts and platform buttons. See [One-click deploy](#one-click-deploy).
- **Database or ephemeral** — Use a database for persistence or run stateless.
- **Admin dashboard** — Manage your instance from a built-in admin UI, including new-release notices. Opt out with `PWP__CHECK_FOR_UPDATES=false`. Docker `stable` tag users should set `PWP__RELEASE_CHANNEL=stable` so the notice tracks that tag.
- **White-label** — Custom theme, logo, site name, and [26 Bootswatch themes](https://docs.pwpush.com/docs/themes/) via env vars.
- **Custom CSS** — Add your own styles; light/dark follows system preference.

### Integrations & API

- **JSON API v2** — Modern `/api/v2` endpoints for create/retrieve/audit/active/expired workflows.
- **Legacy API compatibility** — Existing `/p`, `/f`, `/r` API routes (v1 style) remain available for backwards compatibility.
- **CLI** — Official [pwpush CLI](https://github.com/pglombardo/pwpush-cli) plus [3rd-party tools](https://docs.pwpush.com/docs/3rd-party-tools/) and scripts.
- **31 languages** — UI and secret-URL pages in 31 languages (courtesy of [Translation.io](https://translation.io/?utm_source=pwpush)).

### Trust & community

- **Open source** — Apache 2.0; no black box. Written and maintained by [myself](https://github.com/pglombardo) and the team at [Apnotic](https://apnotic.com) with the help of contributors.
- **15+ years in production** — Used to deliver millions of secrets; [actively maintained](https://github.com/pglombardo/PasswordPusher/graphs/contributors).
- **Trusted worldwide** — Used by thousands of companies around the globe.

---

## Screenshots

| [![Front page](app/assets/images/features/front-page-thumb.png)](app/assets/images/features/front-page-large.png) | [![Audit log](app/assets/images/features/audit-log-thumb.png)](app/assets/images/features/audit-log-large.png) | [![Languages](app/assets/images/features/secret-url-languages-thumb.png)](app/assets/images/features/secret-url-languages-large.png) |
|:---:|:---:|:---:|
| **Create a push** | **Audit log** | **Multi-language URLs** |

| [![Password generator](app/assets/images/features/password-generator-thumb.png)](app/assets/images/features/password-generator-large.png) | [![Dark theme](app/assets/images/features/dark-theme-thumb.png)](app/assets/images/features/dark-theme.gif) | [![Preliminary step](app/assets/images/features/preliminary-step-thumb.png)](app/assets/images/features/preliminary-step.gif) |
|:---:|:---:|:---:|
| **Password generator** | **Dark theme** | **Optional preview step** |

---

## Editions

| | **Open source (this repo)** | **Pro (pwpush.com)** |
|---|---|---|
| **Try it** | [oss.pwpush.com](https://oss.pwpush.com) | [pwpush.com](https://pwpush.com) |
| **Use case** | Self-host or use OSS demo | Hosted Pro with extra features |
| **Details** | Full source here; you deploy or use the OSS demo. | Pro features are [periodically migrated](https://docs.pwpush.com/docs/editions/) to OSS. |

**Feature comparison:** [pwpush.com/features#matrix](https://pwpush.com/features#matrix)

### Self-Hosted Password Pusher Pro

Self-hosted **Pro** (with licensing) is now available. Pro features not yet in OSS will be available for self-hosted deployments.

---

## Quick Start

### Use the hosted service

No setup: **[pwpush.com](https://pwpush.com)** — create a push and share the link.

### One-click deploy

Deploy your own instance without setting up a server. You pay the provider directly. This is self-hosting, separate from the hosted service at [pwpush.com](https://pwpush.com).

<table>
  <tr>
    <td align="center" valign="top" width="33%">
      <a href="https://appdonia.com/self-host/password-pusher"><img alt="Deploy on Appdonia" width="242" height="48" src="https://appdonia.com/images/badges/deploy-on-appdonia.svg"></a><br>
      <a href="https://appdonia.com/self-host/password-pusher"><strong>Appdonia</strong></a><br>
      Deploys Password Pusher on a server of your own from the Appdonia app catalog.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://cloudzy.com/marketplace/password-pusher"><img alt="Deploy on Cloudzy" width="305" height="48" src="https://img.shields.io/badge/Deploy_on-Cloudzy-0EA5E9?style=for-the-badge&logo=cloud&logoColor=white"></a><br>
      <a href="https://cloudzy.com/marketplace/password-pusher"><strong>Cloudzy</strong></a><br>
      Marketplace VPS. Cloudzy handles deployment and infrastructure support.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://cloud.digitalocean.com/apps/new?repo=https://github.com/pglombardo/PasswordPusher/tree/master"><img alt="Deploy to DigitalOcean" width="302" height="48" src="https://www.deploytodo.com/do-btn-blue.svg"></a><br>
      <a href="https://cloud.digitalocean.com/apps/new?repo=https://github.com/pglombardo/PasswordPusher/tree/master"><strong>DigitalOcean App Platform</strong></a><br>
      <a href=".do/deploy.template.yaml"><code>.do/deploy.template.yaml</code></a> builds the production Docker image and attaches Postgres. Replace the two secret placeholders before launch.
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="33%">
      <a href="https://elest.io/open-source/password"><img alt="Deploy on Elestio" width="215" height="48" src="https://dash.elest.io/deploy-on-elestio.png"></a><br>
      <a href="https://elest.io/open-source/password"><strong>Elestio</strong></a><br>
      Managed hosting on 9 cloud providers. Pick a provider and region; updates and backups are included.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://www.heroku.com/deploy?template=https://github.com/pglombardo/PasswordPusher"><img alt="Deploy to Heroku" width="221" height="48" src="https://www.herokucdn.com/deploy/button.svg"></a><br>
      <a href="https://www.heroku.com/deploy?template=https://github.com/pglombardo/PasswordPusher"><strong>Heroku</strong></a><br>
      Uses <a href="app.json"><code>app.json</code></a>. Heroku charges for the web dyno, worker dyno, and Postgres.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://www.hostinger.com/applications/password-pusher"><img alt="Deploy on Hostinger" width="364" height="48" src="https://img.shields.io/badge/Deploy_on-Hostinger-673DE6?style=for-the-badge&logo=hostinger&logoColor=white"></a><br>
      <a href="https://www.hostinger.com/applications/password-pusher"><strong>Hostinger</strong></a><br>
      One-click Docker deploy on a Hostinger VPS. Hostinger maintains the application template.
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="33%">
      <a href="https://nocthost.com/apps/password-pusher"><img alt="Deploy on NoctHost" width="250" height="48" src="https://img.shields.io/badge/Deploy_on-NoctHost-27272a?style=for-the-badge"></a><br>
      <a href="https://nocthost.com/apps/password-pusher"><strong>NoctHost</strong></a><br>
      Deploys Password Pusher OSS with Docker Compose and persistent SQLite storage on your own Ubuntu VPS.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://noderings.com/deploy/password-pusher"><img alt="Deploy on NodeRings" height="48" src="https://noderings.com/badges/deploy-on-noderings.svg"></a><br>
      <a href="https://noderings.com/deploy/password-pusher"><strong>NodeRings</strong></a><br>
      NodeRings is a VPS marketplace with independent providers. Pick a region and a provider, and Password Pusher is installed on first boot.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://pethost.dev/templates/password-pusher/"><img alt="Deploy on Pethost" width="232" height="48" src="https://pethost.dev/button.svg"></a><br>
      <a href="https://pethost.dev/templates/password-pusher/"><strong>Pethost</strong></a><br>
      A one-click template on a server of your own plan, with SQLite in a volume and nightly backups.
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="33%">
      <a href="https://www.pikapods.com/pods?run=pwpush"><img alt="Run on PikaPods" width="221" height="48" src="https://www.pikapods.com/static/run-button.svg"></a><br>
      <a href="https://www.pikapods.com/pods?run=pwpush"><strong>PikaPods</strong></a><br>
      Managed pod from their app catalog.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://podway.io/start?app=password-pusher&amp;ref=docs-pwpush"><img alt="Deploy on Podway" width="226" height="48" src="https://podway.io/img/deploy-on-podway.svg"></a><br>
      <a href="https://podway.io/start?app=password-pusher&amp;ref=docs-pwpush"><strong>Podway</strong></a><br>
      Runs Password Pusher on its own small machine with HTTPS, nightly backups and safe weekly updates.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://app.railyard.run/deploy?repo=https://github.com/pglombardo/PasswordPusher"><img alt="Deploy to Railyard" width="204" height="48" src="https://app.railyard.run/deploy/badge"></a><br>
      <a href="https://app.railyard.run/deploy?repo=https://github.com/pglombardo/PasswordPusher"><strong>Railyard</strong></a><br>
      Free, BYO-server PaaS. Deploys to a server in your own DigitalOcean, Hetzner, Vultr or AWS account, reading the Dockerfile here directly.
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="33%">
      <a href="https://render.com/deploy?repo=https://github.com/pglombardo/PasswordPusher"><img alt="Deploy to Render" width="184" height="48" src="https://render.com/images/deploy-to-render-button.svg"></a><br>
      <a href="https://render.com/deploy?repo=https://github.com/pglombardo/PasswordPusher"><strong>Render</strong></a><br>
      <a href="render.yaml"><code>render.yaml</code></a> builds the production Docker image with Postgres and a disk for uploads.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://www.simafri.com/en/guides/self-host-password-pusher/"><img alt="Self-host on Simafri" width="216" height="48" src="https://www.simafri.com/assets/img/self-host-on-simafri.svg"></a><br>
      <a href="https://www.simafri.com/en/guides/self-host-password-pusher/"><strong>Simafri</strong></a><br>
      Managed VPS that Simafri runs, with system updates, 24/7 monitoring and encrypted nightly backups, and a tested guide for Docker Compose with PostgreSQL.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://weeny.cloud/deploy/password-pusher"><img alt="Deploy on Weeny Cloud" width="232" height="48" src="https://weeny.cloud/deploy-on-weeny-cloud.svg"></a><br>
      <a href="https://weeny.cloud/recipes/password-pusher"><strong>Weeny Cloud</strong></a><br>
      Deploy with SQLite and persistent file storage on your own VM.
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="33%">
      <a href="https://zop.dev/zopday/app/deploy?image=pglombardo/pwpush:latest&amp;port=5100&amp;name=pwpush&amp;utm_source=github&amp;utm_medium=one_click&amp;utm_content=passwordpusher"><img alt="Deploy to ZopDay" width="225" height="48" src="https://zop.dev/deploytozopday-inkhard.svg"></a><br>
      <a href="https://zop.dev/zopday/oss?utm_source=github&amp;utm_medium=one_click&amp;utm_content=passwordpusher"><strong>ZopDay</strong></a><br>
      Run it on managed ZopCloud or in an AWS or GCP account you already own.
    </td>
    <td align="center" valign="top" width="33%"></td>
    <td align="center" valign="top" width="33%"></td>
  </tr>
</table>

Railway and Fly.io are not marketplace buttons. Launch from their dashboard or CLI using the config in this repo:

<table>
  <tr>
    <td align="center" valign="top" width="33%">
      <a href="https://fly.io/"><img alt="Fly.io" width="152" height="48" src="https://img.shields.io/badge/Fly.io-24175B?style=for-the-badge&logo=flydotio&logoColor=white"></a><br>
      <a href="https://fly.io/"><strong>Fly.io</strong></a><br>
      <a href="fly.toml"><code>fly.toml</code></a> and <code>containers/docker/Dockerfile</code>. Run <code>fly launch</code>, set secrets, then attach Postgres.
    </td>
    <td align="center" valign="top" width="33%">
      <a href="https://railway.com/"><img alt="Railway" width="181" height="48" src="https://img.shields.io/badge/Railway-0B0D0E?style=for-the-badge&logo=railway&logoColor=white"></a><br>
      <a href="https://railway.com/"><strong>Railway</strong></a><br>
      Connect this repo. <a href="railway.toml"><code>railway.toml</code></a> sets the Dockerfile. Add Postgres and set <code>SECRET_KEY_BASE</code> and <code>PWPUSH_MASTER_KEY</code> in the dashboard.
    </td>
    <td width="33%"></td>
  </tr>
</table>

Install details: **[docs.pwpush.com/docs/installation](https://docs.pwpush.com/docs/installation/)**.

### Run your own instance with Docker Compose

1. Point a DNS record to your server (e.g. `pwpush.example.com`).
2. Clone this repo or download [docker-compose.yml](https://raw.githubusercontent.com/pglombardo/PasswordPusher/refs/heads/master/docker-compose.yml).
3. In `docker-compose.yml`, uncomment and set:
   - `TLS_DOMAIN: 'pwpush.example.com'` (for automatic Let’s Encrypt TLS).
   - Optionally set `PWPUSH_MASTER_KEY` (see comments in the file; generate at [us.pwpush.com/generate_key](https://us.pwpush.com/generate_key)).
4. Run:

```bash
docker compose up -d
```

Open `https://pwpush.example.com`. The Compose file includes persistent storage, health checks, and is suitable for production.

_Note: If you didn't set `TLS_DOMAIN`, uncomment port 5100 and visit the application on http://your-ip:5100_

### Large file uploads

Supported file storage backends ([configuration](https://docs.pwpush.com/docs/self-hosted-configuration/#file-storage-backends)):

<table>
  <tr>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#local-disk"><img src="app/assets/images/storage-backends/local-disk.svg#gh-light-mode-only" alt="Local disk" height="40"><img src="app/assets/images/storage-backends/local-disk-dark.svg#gh-dark-mode-only" alt="Local disk" height="40"></a><br>
      Local disk
    </td>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#amazon-s3"><img src="app/assets/images/storage-backends/amazon-s3.svg" alt="Amazon S3" height="40"></a><br>
      Amazon S3
    </td>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#google-cloud-storage"><img src="app/assets/images/storage-backends/google-cloud-storage.svg" alt="Google Cloud Storage" height="40"></a><br>
      Google Cloud Storage
    </td>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#azure-storage"><img src="app/assets/images/storage-backends/azure-blob-storage.svg" alt="Azure Blob Storage" height="40"></a><br>
      Azure Blob Storage
    </td>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#minio"><img src="app/assets/images/storage-backends/minio.svg" alt="MinIO" height="40"></a><br>
      MinIO
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#backblaze-b2"><img src="app/assets/images/storage-backends/backblaze-b2.svg" alt="Backblaze B2" height="40"></a><br>
      Backblaze B2
    </td>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#cloudflare-r2"><img src="app/assets/images/storage-backends/cloudflare-r2.svg" alt="Cloudflare R2" height="40"></a><br>
      Cloudflare R2
    </td>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#digital-ocean-spaces"><img src="app/assets/images/storage-backends/digitalocean-spaces.svg" alt="DigitalOcean Spaces" height="40"></a><br>
      DigitalOcean Spaces
    </td>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#linode-object-storage"><img src="app/assets/images/storage-backends/linode-akamai.svg" alt="Linode (Akamai) Object Storage" height="40"></a><br>
      Linode (Akamai)
    </td>
    <td align="center" valign="top" width="20%">
      <a href="https://docs.pwpush.com/docs/self-hosted-configuration/#wasabi"><img src="app/assets/images/storage-backends/wasabi.svg" alt="Wasabi" height="40"></a><br>
      Wasabi
    </td>
  </tr>
</table>

File pushes accept up to **100GB per file** by default (`PWP__FILES__MAX_FILE_SIZE`). Set that to `0` or `unlimited` for no application-level cap. The web form checks the size before upload starts; the server also rejects oversized direct-upload blob creates and JSON API attachments.

Signed **download** URLs expire after 5 minutes (`PWP__FILES__BLOB_URLS_EXPIRE_IN`). Signed **upload** URLs expire after 1 hour (`PWP__FILES__DIRECT_UPLOAD_URLS_EXPIRE_IN`) so large PUTs can finish. Longer download URLs help big downloads complete; they also leave a leaked link valid longer.

**S3-compatible storage** (`PWP__FILES__STORAGE` of `amazon`, `minio`, or the other S3 entries in `config/storage.yml`) uploads large files in parts directly to the bucket. The browser splits each file into parts of `PWP__FILES__MULTIPART_PART_SIZE` (default `16MB`, minimum `10MB`), PUTs parts in parallel (`PWP__FILES__MULTIPART_CONCURRENCY`, default `4`), shows progress, retries failed parts, and can pause/resume within the same page session. Cancel aborts the in-progress multipart upload. Files smaller than the part size keep the existing single PUT.

**Local disk storage** (`PWP__FILES__STORAGE=local`) uploads large files in 16MB chunks through Password Pusher (not a single PUT of the whole file). The browser shows progress, retries failed chunks, can pause/resume, and cancel cleans up the partial file. Abandoned incomplete uploads are purged automatically after one day. Finalize moves the assembled bytes into the Active Storage blob path (no extra full-file copy). Files smaller than 16MB keep the existing direct-upload path. Google Cloud Storage and Azure Blob are unchanged.

The JSON API and CLI still send files in one request; large API uploads are later work.

S3-compatible buckets need CORS so the browser can PUT parts and read the `ETag` used to complete the upload:

```json
{
  "CORSRules": [
    {
      "AllowedOrigins": ["https://pwpush.example.com"],
      "AllowedMethods": ["PUT", "HEAD", "GET"],
      "AllowedHeaders": ["*"],
      "ExposeHeaders": ["ETag", "etag"],
      "MaxAgeSeconds": 3600
    }
  ]
}
```

Also add a lifecycle rule that aborts incomplete multipart uploads (for example after 1 day) so cancelled or abandoned uploads do not remain in the bucket:

```json
{
  "Rules": [
    {
      "ID": "abort-incomplete-multipart-uploads",
      "Status": "Enabled",
      "Filter": { "Prefix": "" },
      "AbortIncompleteMultipartUpload": { "DaysAfterInitiation": 1 }
    }
  ]
}
```

MinIO example (`mc` against alias `pwpush`):

```bash
mc mb --ignore-existing pwpush/pwpush-files
mc cors set pwpush/pwpush-files cors.json
mc ilm import pwpush/pwpush-files < lifecycle.json
```

A reverse proxy in front of Puma/Thruster must allow the body through:

- nginx: `client_max_body_size` is the whole request (not each file; the nginx default is 1MB). The example uses `1024G` (nginx has no `T` suffix) so 10 × 100GB API uploads plus multipart overhead fit. Local-disk **web** chunked uploads only need the proxy to allow a 16MB chunk (plus JSON create/complete). Also set `proxy_request_buffering off` and long `proxy_*_timeout` / `client_body_timeout` values. See [containers/examples/pwpush-and-nginx](containers/examples/pwpush-and-nginx). Direct-to-bucket multipart PUTs do not pass through nginx.
- Thruster (`bin/web`): raise `HTTP_IDLE_TIMEOUT`, `HTTP_READ_TIMEOUT`, and `HTTP_WRITE_TIMEOUT` (defaults 60/30/30 seconds) so a slow 16MB chunk is not cut off. `MAX_REQUEST_BODY=0` is already unlimited.
- Cloudflare: typical plans cap HTTP request bodies at 100MB. Direct uploads to S3, GCS, or Azure PUT to the bucket host and skip that cap. Local-disk **web** uploads send 16MB chunks, which fit under that cap; JSON API attachments that pass through Cloudflare still cannot exceed 100MB.

Azure Blob direct uploads need `azure-blob` 0.10+ (already in this repo). That gem signs SAS URLs as `sv=2024-05-04`, which raises the Put Blob cap from 256MB to 5000 MiB. Larger Azure files still need a later multipart phase.

### Local development

| File / path | Use |
|-------------|-----|
| [.devcontainer/](.devcontainer/) | VS Code / GitHub Codespaces: Ruby + Postgres, repo mounted at `/workspace`, `bin/setup`. |

Production image build: [containers/docker/Dockerfile](containers/docker/Dockerfile). Root [docker-compose.yml](docker-compose.yml) uses the published image; [.devcontainer/docker-compose.yml](.devcontainer/docker-compose.yml) is for development with a mounted working tree.

### Use the API, CLI, or integrations

For API usage, CLI tools, and integrations:

- **pwpush CLI**: [github.com/pglombardo/pwpush-cli](https://github.com/pglombardo/pwpush-cli) — Official command-line tool for pushing secrets from the terminal
- API v2 docs: [docs.pwpush.com/docs/api-v2](https://docs.pwpush.com/docs/api-v2/)
- OSS API endpoint reference in-app: `/api/v2/version` and `/api/v2/pushes`
- 3rd-party tools: [docs.pwpush.com/docs/3rd-party-tools](https://docs.pwpush.com/docs/3rd-party-tools/)

Quick API v2 smoke test:

```bash
curl -s https://YOUR_HOST/api/v2/version
```

---

## Tools & Extensions

Enhance Password Pusher with these official companion tools:

| CLI | Chrome Extension |
|:---:|:---:|
| [![pwpush CLI](https://img.shields.io/badge/CLI-pwpush--cli-3776AB?style=for-the-badge&logo=python&logoColor=white)](https://github.com/pglombardo/pwpush-cli) | [![Chrome Extension](https://img.shields.io/badge/Chrome-Extension-4285F4?style=for-the-badge&logo=googlechrome&logoColor=white)](https://chromewebstore.google.com/detail/djdnbhbnimfpfmnocchfhjahinieaacg) |
| Command-line tool for pushing secrets from the terminal | Create pushes directly from your browser with self-hosted & APIv2 support |

---

## Documentation

Full docs: **[docs.pwpush.com](https://docs.pwpush.com)** — installation, configuration, API, themes, and more.

---

## Language translations

**[Translation.io](https://translation.io/?utm_source=pwpush)** has provided free translation tooling for the OSS version of Password Pusher. The app ships with **31 UI languages**.

[![Translation.io](app/assets/images/partners/translation-io-banner.png)](https://translation.io/?utm_source=pwpush)

Consider [Translation.io](https://translation.io/?utm_source=pwpush) for your company or project’s translation needs.

---

## Credits

### Security researchers

- **Kullai Metikala** — [GitHub](https://github.com/kullaisec) \| [LinkedIn](https://www.linkedin.com/in/kullai-metikala-8378b122a/)
- [Positive Technologies](https://global.ptsecurity.com)
- **Igniter** — [GitHub](https://github.com/igniter07)

### Translators

| Name | Language |
|------|----------|
| [Oyale](https://github.com/oyale) | [Catalan](https://pwpush.com/ca), [Spanish](https://pwpush.com/es) |
| Finn Skaaning | [Danish](https://pwpush.com/da/p/ny) |
| [Mihail Tchetchelnitski](https://github.com/mtchetch) | [Finnish](https://pwpush.com/fi/p/uusi) |
| [Thibaut](https://github.com/tibo59) | [French](https://pwpush.com/fr/p/Nouveau) |
| Thomas Wölk | [German](https://pwpush.com/de/p/neu) — [GitHub](https://github.com/confluencepoint), [Twitter](https://twitter.com/confluencepoint) |
| Martin Otto | [German](https://pwpush.com/de/p/neu) |
| Robin Jørgensen | [Norwegian](https://pwpush.com/no/p/ny) |
| [Łukasz](https://github.com/drpt) | [Polish](https://pwpush.com/pl/p/nowy) |
| [Jair Henrique](https://github.com/jairhenrique/), [Fabrício Rodrigues](https://www.linkedin.com/in/ifabriciorodrigues/), [Ivan Freitas](https://github.com/IvanMFreitas), Sara Faria | [Portuguese (BR)](https://pwpush.com/pt-br/p/novo) |
| Pedro Marques | [European Portuguese](https://pwpush.com/pt-pt/p/novo) |
| johan323, Fredrik Arvas | [Swedish](https://eu.pwpush.com/p/new?locale=sv) |

Thanks also to [Translation.io](https://translation.io) for managing translations (free for open source).

### Containers & infrastructure

- [@fiskhest](https://github.com/fiskhest) — [Kubernetes manifests](https://github.com/pglombardo/PasswordPusher/tree/master/containers/kubernetes)
- [@sfarosu](https://github.com/sfarosu) — [Docker, Kubernetes & OpenShift support](https://github.com/pglombardo/PasswordPusher/pull/82)
- [sirux88](https://github.com/sirux88) — Docker cleanup and multistage builds

### Other

- [@iandunn](https://github.com/iandunn) — Password form security
- [Kasper Grubbe](https://github.com/kaspergrubbe) — [JSON POST fix](https://github.com/pglombardo/PasswordPusher/pull/3)
- [JarvisAndPi](http://www.reddit.com/user/JarvisAndPi) — Favicon design

More: [Contributors](https://github.com/pglombardo/PasswordPusher/graphs/contributors)

---

## Stay updated

- **Newsletter** — [Sign up](https://buttondown.email/pwpush?tag=github) for release notes, security updates, and tips.
- **Social** — [X](https://x.com/pwpush), [Reddit](https://www.reddit.com/r/pwpush), [Facebook](https://www.facebook.com/pwpush)

---

## Donations

🛑 **Because of some abuse, the donation link is temporarily disabled.  Contact support@pwpush.com if you'd like to donate**

--> _To those testing various cards and failing, do what you do but please not here.  We can't risk getting the account flagged in Stripe - we're not big enough to deal with that type of damage.  I hope you can understand our position._

Donations are **optional**. Password Pusher is and will remain open source and free to use.

If it’s useful to you and you’d like to support development, donations are greatly appreciated and go toward hosting, maintenance, testing, and new features.

| [![Donate QR](https://pwpush.fra1.cdn.digitaloceanspaces.com/misc/pwpush-donate-stripe-qr-small.png)](https://buy.stripe.com/7sI4gCgTT1tr6WY3cd) | [**Donate via Stripe**](https://buy.stripe.com/7sI4gCgTT1tr6WY3cd) |
|---|---|

You can also support the project with a [paid plan on pwpush.com](https://pwpush.com/pricing).

**Note:** Password Pusher is operated by Apnotic, LLC. Donations support the project but are not tax-deductible charitable contributions. See [FAQ](https://docs.pwpush.com/docs/faq/) for more on [Apnotic](https://docs.pwpush.com/docs/faq/#what-is-apnotic) and [trust & security](https://docs.pwpush.com/docs/faq/#trust-is-a-concern--why-should-i-trust-and-use-password-pusher).

---

## Star history

[![Star History Chart](https://star-history.dera.page/svg?repos=pglombardo/PasswordPusher&type=date&legend=top-left)](https://star-history.dera.page/#pglombardo/PasswordPusher&type=date&legend=top-left)

---

## License

This project is licensed under the **Apache License 2.0**. See [LICENSE](https://github.com/pglombardo/PasswordPusher/blob/master/LICENSE) for details.

---

## Citation

```bibtex
@misc{PasswordPusher,
  author = {Peter Giacomo Lombardo},
  title = {Password Pusher: Securely share sensitive information with automatic expiration and deletion. Track who, what and when with full audit logs.},
  year = {2026},
  publisher = {GitHub},
  howpublished = {\url{https://github.com/pglombardo/PasswordPusher}}
}
```
