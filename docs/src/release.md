# Release

Releases are point bumps for chores (`0.4.0` -> `0.4.1`) and minor bumps for
material changes (`0.4.0` -> `0.5.0`), automated through `just`:

```sh
just release-patch   # bump patch version, tag, push, wait for the release workflow, deploy tap, verify
```

Assets: `codex-ticketing-<platform>` archives for macOS, linux-amd64,
linux-arm64 and windows-amd64, each with a `.sha256` digest beside it. The
runtime archive is fetched from the pinned upstream release and its SHA-256
is verified against the digest GitHub publishes per asset (fail-closed).

# Homebrew tap

```sh
just deploy-tap <version>   # push the formula to prompt-cult/tap
brew install prompt-cult/tap/codex-ticketing
```

# Man pages + completions

Regenerate the committed man page and shell completions after a version bump:

```sh
just gen-docs
```
