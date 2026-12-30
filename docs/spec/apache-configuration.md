# Apache2 Production Configuration

**Last verified:** 2026-12-19 (against `etc/templates/apache2.conf.erb` and `docker/e2app/`)

## Overview

This document describes the Apache2 configuration for Everything2, focusing on production settings optimized for performance, security, and reliability in AWS ECS Fargate environments.

**Architecture (post-PSGI):** Apache is a **pure reverse proxy** in front of the application. All dynamic requests are proxied to a Starman/PSGI backend listening on `127.0.0.1:5000` (started by `apache2_wrapper.rb`); Apache itself runs **no application code and does not load mod_perl**. Apache uses **MPM Event** (the old mod_perl-mandated MPM Prefork is gone). The legacy mod_perl path and its `E2_PSGI` toggle were removed in the full PSGI cutover (#4234); this config is PSGI-only. See `etc/templates/apache2.conf.erb` for the live source of truth.

## Configuration Files

### Main Configuration Template

**Location:** `etc/templates/apache2.conf.erb`

This ERB template is processed by `docker/e2app/apache2_wrapper.rb` during container startup to generate the final Apache configuration.

### Virtual Host Configuration

The virtual host lives in the same template: the `<VirtualHost _default_:80>` block in `apache2.conf.erb`, with the reverse-proxy (`ProxyPass`/`ProxyPassReverse`) directives to Starman and the access-control rules. There is no separate vhost template (the old `everything.erb` is gone; `etc/templates/` holds only `apache2.conf.erb` and `apache2.service.erb`).

### Enabled modules

Set in `docker/e2app/Dockerfile`: deflate, brotli, rewrite, authz_core, proxy, proxy_http, mpm_event, status, qos, remoteip, headers. The `final` image stage removes mod_perl's `perl.load`.

## Production Settings

### Connection Handling

#### ListenBacklog

```apache
Listen 80
ListenBacklog 511
```

**Purpose:** Controls the TCP listen queue depth for incoming connections.

**Note:** The application listens only on port 80 (HTTP). TLS is terminated at the ALB, which forwards HTTP traffic to the containers.

**Value:** `511` - Maximum pending connections allowed to queue while Apache workers are busy.

**Rationale:**
- Handles traffic spikes without dropping connections
- Matches typical Linux kernel maximum (`net.core.somaxconn`)
- Provides adequate buffer in front of the configured `MaxRequestWorkers` (100 in prod)
- Prevents connection refused errors during bursts

**Production Impact:**
- During traffic spikes, connections wait in queue rather than being rejected
- Reduces likelihood of 503 errors from the load balancer
- Works in conjunction with ELB health checks to manage traffic flow

### Timeout Settings

```apache
Timeout 300
KeepAlive On
MaxKeepAliveRequests 500
KeepAliveTimeout 15
```

**Timeout:** Maximum time in seconds for request/response cycle (5 minutes)
- Long enough for database-intensive operations
- Short enough to prevent resource exhaustion

**KeepAlive:** Enable persistent connections
- Reduces latency for subsequent requests from same client
- Decreases server load from TCP handshakes

**MaxKeepAliveRequests:** Maximum requests per persistent connection
- 500 (client connections arrive from the ALB, which reuses them)
- Cheap under mpm_event; keep-alive connections don't hold a Starman worker

**KeepAliveTimeout:** Seconds to wait for next request on persistent connection
- 15 seconds balances responsiveness with worker availability
- Shorter than Timeout to free workers faster

### MPM Event Settings (Production)

```apache
<IfDefine E2_PRODUCTION>
Define E2StartServers 2
Define E2ServerLimit 4
Define E2ThreadsPerChild 25
Define E2MinSpareThreads 25
Define E2MaxSpareThreads 75
Define E2MaxRequestWorkers 100
Define E2MaxConnections 5000
</IfDefine>

<IfModule mpm_event_module>
  StartServers            ${E2StartServers}
  ServerLimit             ${E2ServerLimit}
  ThreadLimit             ${E2ThreadsPerChild}
  ThreadsPerChild         ${E2ThreadsPerChild}
  MinSpareThreads         ${E2MinSpareThreads}
  MaxSpareThreads         ${E2MaxSpareThreads}
  MaxRequestWorkers       ${E2MaxRequestWorkers}
  MaxConnectionsPerChild  ${E2MaxConnections}
</IfModule>
```

**Why MPM Event (not Prefork)?**
- mod_perl is gone, so the constraint that mandated Prefork is gone with it.
- Apache only proxies; threads handle client connections cheaply.
- **Effective request concurrency is bounded at the backend by `STARMAN_WORKERS`, not by Apache.** `MaxRequestWorkers` here is generous headroom for client connections, not a cap on parallel application work, and is *not* a per-worker-memory budget the way the old Prefork model was — Apache proxy threads are lightweight.

**StartServers (2) / ServerLimit (4) / ThreadsPerChild (25):**
- Apache spawns a small number of multi-threaded child processes.
- `ServerLimit × ThreadsPerChild` (4 × 25 = 100) is the hard ceiling, matching `MaxRequestWorkers`.

**MinSpareThreads (25) / MaxSpareThreads (75):**
- Apache maintains a pool of idle worker threads for bursts.

**MaxRequestWorkers (100):**
- Maximum concurrent connections Apache will service.
- Memory is no longer the binding constraint (no mod_perl interpreter per worker); the real application concurrency limit is the Starman worker count at `127.0.0.1:5000`.

**MaxConnectionsPerChild (5000):**
- Number of connections each child process handles before recycling, for general hygiene. Far less critical than under mod_perl, since Apache holds no application state or Perl memory.

### Development Settings

```apache
<IfDefine E2_DEVELOPMENT>
Define E2StartServers 1
Define E2ServerLimit 2
Define E2ThreadsPerChild 25
Define E2MinSpareThreads 10
Define E2MaxSpareThreads 50
Define E2MaxRequestWorkers 50
Define E2MaxConnections 0
</IfDefine>
```

**Purpose:** Lightweight configuration for local development

**MaxConnections (0):** Child processes never recycle on a connection count.

**Note:** E2_DEVELOPMENT vs E2_PRODUCTION set based on `node["override_configuration"]` in ERB template

### Security Headers

```apache
UseCanonicalName On
ServerTokens Prod
ServerSignature EMail
TraceEnable Off
```

**UseCanonicalName On:**
- Forces Apache to use ServerName for self-referential URLs
- Prevents Host header injection attacks

**ServerTokens Prod:**
- Minimal server version information in headers
- Only reveals "Apache" (not version, OS, modules)
- Reduces information leakage to attackers

**ServerSignature EMail:**
- Shows admin email in error pages
- Balances user support with security

**TraceEnable Off:**
- Disables HTTP TRACE method
- Prevents cross-site tracing (XST) attacks

**Response headers** (vhost, `Header always set`, needs mod_headers):
- `X-Frame-Options: DENY` and `Content-Security-Policy: frame-ancestors 'none'; object-src 'none'; base-uri 'self'` (no framing, no plugins, no `<base>` to another site)
- `X-Content-Type-Options: nosniff` and `Referrer-Policy: strict-origin-when-cross-origin`
- `Strict-Transport-Security: max-age=86400` (only takes effect over HTTPS, i.e. via the ALB)

Pages also carry `Content-Security-Policy-Report-Only` with a nonce-based `script-src`. The app sends it, not Apache (`Everything::Router::script_policy`), because the nonce changes on every page. On a sample of page loads the browser reports violations to `/api/client_errors`, logged as `policy_violation`; in production they are in the CloudWatch group `/aws/e2/client-errors`.

### SSL/TLS Architecture

**Note:** TLS termination is handled at the ALB (no CloudFront):
- **ALB** terminates client TLS connections (TLS 1.2+ enforced)
- **Containers** receive HTTP traffic from the ALB on port 80

Apache does not handle TLS. mod_ssl is not enabled and the template has no SSL configuration.

### Environment Variables

```apache
# AWS Fargate awareness
PassEnv AWS_CONTAINER_CREDENTIALS_RELATIVE_URI
PassEnv AWS_DEFAULT_REGION

# Docker environment detection
PassEnv E2_DOCKER

# Application configuration
PassEnv E2_MAINTENANCE_MESSAGE
PassEnv E2_DBSERV
```

**Purpose:** Pass container environment variables into Apache's environment. Under PSGI the app reads its environment from the Starman process, which inherits the container env directly, so these `PassEnv` lines are mostly vestigial.

**AWS Variables:**
- Enable IAM role-based AWS API access
- Used by Everything::S3 module for S3 operations

**E2_DOCKER:**
- Signals application it's running in containerized environment
- Affects logging, paths, and resource discovery

**E2_MAINTENANCE_MESSAGE:**
- Allows dynamic maintenance page without code changes
- Set via ECS task definition environment variable

**E2_DBSERV:**
- Database server hostname/IP
- Allows different databases for dev/staging/production
- Overrides default 'localhost'

### Logging

#### Access log format

```apache
LogFormat "{\"time\":\"%{%Y-%m-%d}tT%{%T}t.%{msec_frac}tZ\",\"process\":\"%D\",\"filename\":\"%f\",\"remoteIP\":\"%a\",\"host\":\"%V\",\"request\":\"%U\",\"query\":\"%q\",\"method\":\"%m\",\"status\":\"%>s\",\"userAgent\":\"%{User-agent}i\",\"referer\":\"%{Referer}i\"}" cloudwatch
```

**Format:** JSON. Despite the name, it is used only by the **dev** `CustomLog` (`/var/log/apache2/e2.access.*.log`). Production defines no `CustomLog`, so Apache writes no access log in prod; per-request logs come from the ALB access logs in S3 (`elblogs.everything2.com`). In prod, `ErrorLog` (`/etc/apache2/logs/error_log`) is symlinked to stderr by `apache2_wrapper.rb` and lands in `/aws/fargate/fargate-app-awslogs`.

**Fields:**
- `time`: ISO 8601 timestamp with milliseconds
- `process`: Request duration in microseconds
- `filename`: File that handled request (for static assets; dynamic requests are proxied to Starman)
- `remoteIP`: client IP as resolved by `mod_remoteip` (`%a`)
- `host`: Virtual host name
- `request`: URI path (without query string)
- `query`: Query string parameters
- `method`: HTTP method (GET, POST, etc.)
- `status`: HTTP status code
- `userAgent`: Client user agent
- `referer`: Referring page

**Advantages:**
- CloudWatch Insights can query JSON fields
- Easy to filter, aggregate, and analyze
- No parsing required for log analysis

#### Health Check Logging

```apache
BrowserMatch "^ELB-HealthChecker" loghealthcheck
```

Only the `loghealthcheck` env flag remains; no log uses it. `/health.pl` is marked `dontlog`. The health app itself does not log (see [health-checks.md](../health-checks.md)).

#### Development Logging

```apache
<IfDefine E2_DEVELOPMENT>
  ErrorLogFormat "{\"time\":\"%{%usec_frac}t\", \"function\" : \"[%-m:%l]\", \"process\" : \"[pid%P]\" ,\"message\" : \"%M\"}"
  ErrorLog "|/usr/bin/rotatelogs -f /var/log/apache2/e2.error.%Y%m%d%H.log 3600"

  SetEnvIf Remote_Addr "127\.0\.0\.1" dontlog
  SetEnvIf Request_URI "^/server_live\.html$" dontlog
  SetEnvIf Request_URI "favicon.ico$" dontlog
  SetEnvIf Request_URI "^/robots\.txt$" dontlog
</IfDefine>
```

**Development Features:**
- JSON error logs with microsecond timestamps
- Rotated hourly via rotatelogs
- Filters out noise (loopback, `server_live.html`, favicon, robots.txt)
- The app's own log (Starman, warnings, cron sidecar) is `/tmp/development.log`, not these files

### Access Control

```apache
HostnameLookups Off
AccessFileName .htaccess

<Files ~ "^\.ht">
  Order allow,deny
  Deny from all
  Satisfy all
</Files>
```

**HostnameLookups Off:**
- Disables reverse DNS lookups for client IPs
- **Critical for performance:** DNS lookups can add 100-500ms per request
- IP addresses logged instead of hostnames

**AccessFileName:**
- Names `.htaccess`, but every `<Directory>` sets `AllowOverride None`, so none are read

**Files Protection:**
- Prevents access to `.htaccess` and `.htpasswd` files
- Blocks potential information disclosure
- Denies all access regardless of other rules

## Performance Tuning

### Capacity Planning

**Post-PSGI, Apache is not the concurrency constraint.** The old "MaxRequestWorkers = available memory / 150MB per mod_perl worker" formula no longer applies — Apache proxy threads are lightweight and hold no Perl interpreter or application memory. Real application concurrency is governed by the number of **Starman workers** (`STARMAN_WORKERS`) at the `127.0.0.1:5000` backend; size that against container CPU/RAM and database connection budget. Apache's `MaxRequestWorkers` (100 in prod) is generous connection headroom in front of that backend.

### Client IP (mod_remoteip) and Rate Limiting

- `mod_remoteip` takes the client IP from `X-Forwarded-For` set by the ALB, so the access log and the IP bans see real client IPs. Only our own hops are trusted proxies (10/8, 172.16/12, 192.168/16, 127.0.0.1): the ALB appends the address it received the request from, so the client is the rightmost entry outside those ranges.
- The app resolves the client the same way: `Everything::ClientAddress->current` returns the rightmost address in `X-Forwarded-For` + `REMOTE_ADDR` that isn't a private/loopback/link-local hop (`is_ours`), and every IP consumer (IP log, signup and blacklist checks, reCAPTCHA, rate limits, "I like it") uses it.
- `mod_qos` limits how much one address can ask for at a time: 7 requests being answered at once, and 100 in ten seconds, for each container (its Apache processes share the counts). Over that the answer is a 429 with `Retry-After`, until the address is under both again. Nobody is blocked for longer.
  - Refusals aren't in Apache's error log (`LogLevel qos:crit`), but the access log and the load balancer's logs have every 429.
  - Private addresses have no limit, so development and the health checks don't. To try it in development, send an `X-Forwarded-For` with a public address, as `t/515_address_limit.t` does.
  - `E2_ADDRESS_LIMIT=0` in the task definition leaves it out. `QS_LogOnly on` in the template would only log.
  - The numbers come from six days of load balancer logs (December 2026): readers and the search engines' own crawlers were never over them. The first has to be below the number of workers a container has (`STARMAN_WORKERS`, 10), or one address can take them all.
  - It can't do anything about a flood from thousands of addresses that ask for a page each.
- Static IP / user-agent bans come from `etc/apache_blocks.json`; see [apache_blocks.md](apache_blocks.md).

### Monitoring Recommendations

**Key metrics to monitor:**

1. **Apache Connection Utilization** (`mod_status` is enabled at `/server-status`, localhost only):
   ```bash
   curl http://localhost/server-status?auto
   ```
   - Watch `BusyWorkers` / `MaxRequestWorkers` ratio for proxy saturation.
   - Sustained saturation more often points to the **Starman backend** being the bottleneck (workers all busy) than to Apache itself — check backend worker count first.

2. **Memory Usage:**
   ```bash
   docker stats e2devapp
   ```
   - Monitor container memory limit
   - If near limit, reduce workers or increase container memory

3. **Connection Queue Depth:**
   - ALB has no surge queue; watch `TargetResponseTime` and `RejectedConnectionCount`
   - In-container: `ss -ltn` on :80 and :5000

4. **Response Times:**
   - CloudWatch metrics: `TargetResponseTime` on ALB
   - Correlate with worker utilization and queue depth

### Scaling Considerations

**Vertical Scaling (increase container resources):**
- Increase Fargate task CPU/memory and raise the **Starman worker count** — that is the lever that adds application concurrency.
- Apache's `MaxRequestWorkers` rarely needs raising in lockstep, since proxy threads are cheap.

**Horizontal Scaling (add more containers):**
- Increase ECS service desired count
- Auto-scaling based on CPU or custom metrics
- More predictable than vertical scaling
- Better fault tolerance

**ListenBacklog Tuning:**
- Rarely the limit; check Starman worker saturation first
- Maximum effective value limited by kernel `net.core.somaxconn`

## Troubleshooting

### Container Won't Start

**Check Apache configuration syntax:**
```bash
./tools/shell.sh
apache2ctl configtest
```

**Common issues:**
- Invalid ERB template syntax in `etc/templates/*.erb`
- Missing required modules in `mods-enabled/`
- Port 80 already bound

### Connection Refused / 503 Errors

**Possible causes:**
1. **Starman backend saturated/down:** All Starman workers busy, or the backend on `127.0.0.1:5000` isn't responding — Apache returns 502/503 from the proxy. Check the backend first.
2. **All proxy workers busy:** Check `BusyWorkers` at `/server-status`
3. **ListenBacklog exceeded:** Increase backlog or add workers
4. **Container memory limit:** Check `docker stats`, may be OOM killing
5. **Health check failing:** See [health-checks.md](../health-checks.md)

**Debug steps:**
```bash
# Check worker status
curl http://localhost/server-status?auto

# Check listen queue
ss -ltn | grep ':80'

# Check container resources
docker stats e2devapp

# Check logs (dev)
tail -f /tmp/development.log            # app / Starman
tail -f /var/log/apache2/e2.error.*.log # Apache (proxy errors)
# Prod: /aws/fargate/fargate-app-awslogs (Apache error log + Starman stderr)
```

### High Memory Usage

Under PSGI, application memory lives in the **Starman worker processes**, not in Apache. Investigate the `starman`/`perl` processes rather than `apache2`:

```bash
# Memory by process
ps aux --sort=-%mem | head -20

# Starman backend memory
ps aux | grep -E 'starman|perl' | awk '{s+=$6} END {print s/1024 "MB total"}'
```

**Solutions:**
- Tune `STARMAN_WORKERS` (prod 10) and `STARMAN_MAX_REQUESTS` (1000; workers recycle to bound memory). Starman runs with `--preload-app`, so workers share the compiled app copy-on-write.
- Profile application code with NYTProf to find leaks.
- Check for circular references in Perl objects.

## Related Documentation

- [Health Checks](../health-checks.md) - Health check configuration and troubleshooting
- [Apache Access Blocks](apache_blocks.md) - IP and user agent blocking
- [Infrastructure Overview](../infrastructure-overview.md) - AWS architecture
- [Getting Started](../GETTING_STARTED.md) - Development environment setup

## Configuration Templates Reference

### apache2.conf.erb

Main Apache configuration template. Processes based on environment:
- `E2_DEVELOPMENT`: Lightweight, profiling-friendly
- `E2_PRODUCTION`: Optimized for production workloads

### Virtual Host (in apache2.conf.erb)

The `<VirtualHost _default_:80>` block in `apache2.conf.erb` provides:
- Reverse-proxy directives (`ProxyPass` / `ProxyPassReverse`) to the Starman backend on `127.0.0.1:5000`, with `nocanon` and `disablereuse=On`
- Static-asset `ProxyPass ... !` exclusions (css, react, images, static, js, sound, fonts, favicon, robots.txt, verification files, sitemap)
- Access control rules from `apache_blocks.json`
- Document root and directory settings
- Edge compression (brotli with gzip fallback)

### apache2_wrapper.rb

Ruby container entrypoint:
1. In prod, downloads secrets from the private secrets bucket into `/etc/everything/`; in dev, writes the dev DB password and sets up `/tmp/development.log`
2. Renders `/var/bootstrap/etc/apache2.conf.erb` (a copy of `etc/templates/apache2.conf.erb`) to `/etc/apache2/apache2.conf`; the template reads `etc/apache_blocks.json` (it no longer fetches AWS IP ranges; `mod_remoteip` trusts only private and loopback hops)
3. Spawns a supervised Starman loop on `127.0.0.1:5000` (`STARMAN_WORKERS`, `STARMAN_MAX_REQUESTS`)
4. Spawns the cron sidecar loop (always in dev; in prod only with `E2_CRON_ENABLED=1`)
5. Execs Apache in the foreground

**Location:** `docker/e2app/apache2_wrapper.rb`

## Security Best Practices

1. **Keep TLS Current:**
   - TLS is set by the ALB listener's `SslPolicy` in CloudFormation, not by Apache

2. **Minimize Information Disclosure:**
   - Keep `ServerTokens Prod` (never Full)
   - Disable directory listings
   - Custom error pages without version info

3. **Regular Security Updates:**
   - Keep base Docker image updated
   - Update Apache and Perl/Starman packages
   - Monitor CVEs for Apache and OpenSSL

4. **Access Control:**
   - `apache_blocks.json` bans plus application-level IP blacklist enforcement (no WAF — see [infrastructure-overview.md](../infrastructure-overview.md))
   - Review `apache_blocks.json` regularly
   - Monitor failed requests in logs

5. **Resource Limits:**
   - Rate limiting by mod_qos (above); no WAF tier

## Future Improvements

**Potential optimizations:**

1. **HTTP/2 Support:**
   - Now unblocked: mod_perl is gone and Apache already runs MPM Event, so the historical "not compatible with mod_perl / requires Prefork→Event switch" obstacle no longer applies.
   - Enabling HTTP/2 origin-side (or at the ALB) is an optional follow-up.

2. **Request Coalescing:**
   - Implement request queue at application layer
   - Batch similar requests (e.g., multiple users loading same node)
   - Reduce database load

3. **Database Connection Pooling:**
   - Connection lifecycle is now owned by the Starman worker processes (each worker holds its own DB handle), not by Apache::DBI. Tune persistence at the application/Starman layer.

---

*Last verified: 2026-12-19 (post-PSGI: Apache is a pure mpm_event reverse proxy to Starman; mod_perl removed)*
