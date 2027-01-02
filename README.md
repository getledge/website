# getledge.dev

Zero-build static companion website, documentation hub, CLI bootstrap script, and Go vanity-import host for **[Ledge](https://github.com/getledge/ledge)**.

## Structure

- `index.html` — Landing page + root `go-import` / `go-source` meta tags
- `sdk/index.html` — Go vanity-import endpoint for `getledge.dev/sdk` + SDK quick-start guide
- `docs/index.html` — Documentation hub linking to canonical guides in `getledge/ledge`
- `install.sh` — POSIX `/bin/sh` single-node Linux `amd64` server installer with systemd + Caddy auto-HTTPS (`curl -fsSL https://getledge.dev/install.sh | sudo sh`)
- `install-cli.sh` — POSIX `/bin/sh` portable CLI bootstrap installer (`curl -fsSL https://getledge.dev/install-cli.sh | sh`)
- `assets/` — Stylesheet, progressive-enhancement script, favicon, and Ledge UI screenshot
- `CNAME` / `.nojekyll` / `.github/workflows/pages.yml` — GitHub Pages configuration

## Local Preview

No build step or Node/Go toolchain required:

```bash
python3 -m http.server 8080
```

## Go Vanity Import Invariant

`sdk/` is a nested Go module (`sdk/go.mod` declaring `module getledge.dev/sdk`) inside `https://github.com/getledge/ledge`.
Keep the `<meta name="go-import">` prefix as **`getledge.dev`** (not `getledge.dev/sdk`) in both `index.html` and `sdk/index.html`:

```html
<meta name="go-import" content="getledge.dev git https://github.com/getledge/ledge">
```

If any subpackages are added under `sdk/` later, add a matching static `sdk/<subpkg>/index.html` with the same `<meta name="go-import">` tag.

## GitHub Pages & DNS Setup

1. In **Settings → Pages**, set **Source** to **GitHub Actions** and **Custom domain** to `getledge.dev`.
2. Point DNS for `getledge.dev`:
   - `A` records on `@`: `185.199.108.153`, `185.199.109.153`, `185.199.110.153`, `185.199.111.153`
   - `CNAME` on `www`: `getledge.github.io`
3. Once DNS propagates, enable **Enforce HTTPS** in Pages settings.
