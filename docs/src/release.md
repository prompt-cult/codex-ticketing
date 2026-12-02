# Release

Point releases are automated; minor releases remain a deliberate manual act.

```sh
just release-patch   # bump patch, tag, push, wait for the release workflow, deploy tap, verify
```

The command refuses to run from a dirty tree or a non-`main` branch. It follows
the exact release run for the new tag and stops on failure, cancellation, or
timeout. The release workflow validates the tagged commit, regenerates and
checks generated validators, builds deterministic archives, verifies checksums
and embedded versions, smoke-tests the host archive, and only then publishes a
draft release.

Assets are `codex-ticketing-<platform>` archives for macOS arm64, linux-amd64,
linux-arm64 and windows-amd64, each with a `.sha256` digest beside it. The
runtime archive is fetched from the pinned upstream release and its SHA-256 is
verified against the digest GitHub publishes per asset.

## Local Homebrew tap deploy

The tap token stays in the repository's `git-veil` vault. GitHub Actions creates
the release; the maintainer deploys the formula locally:

```sh
just deploy-tap <version>
brew install prompt-cult/tap/codex-ticketing
```

`deploy-tap` reads `.env` with `git-veil cat .env`, uses `TAP_UPDATE_TOKEN`
without printing it, downloads and verifies the published release assets, and
updates `Formula/codex-ticketing.rb` in `prompt-cult/tap`. The committed
`.env.secret` contains a placeholder until the maintainer reveals and edits it:

```sh
git-veil reveal .env
# edit TAP_UPDATE_TOKEN
git-veil hide .env
git add .env.secret
git commit -m "chore: update local deploy secret"
```

## Documentation site

Pages is deployed from `main` by `.github/workflows/pages.yml`; pull requests
build the book without deploying. Enable it once in **Settings → Pages → Build
and deployment → Source: GitHub Actions**. No Pages token is stored in the
repository.

## Man pages and completions

Regenerate the committed man page and shell completions after a version bump:

```sh
just gen-docs
```
