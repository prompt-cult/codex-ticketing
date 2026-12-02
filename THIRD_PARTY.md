# Third-party code

| Component | Version and source | License | Use in codex-ticketing |
| --- | --- | --- | --- |
| [Lunet runtime](https://github.com/lua-lunet/lunet) | pinned v0.19.0, fetched at release/build time (never committed) | MIT OR Apache-2.0 | The runtime that executes `app/main.lua`: HTTP + SQLite drivers, embed SDK used by `scripts/build_embed_macos.sh` |
| [jtd-codegen](https://github.com/programme-lunet/jtd-codegen) (via `make ui-init`) | latest release binary | MIT OR Apache-2.0 | Generates `app/web/generated/*.mjs` validators from `schemas/*.jtd.json` |
| [mdBook](https://github.com/rust-lang/mdBook) + [mdbook-mermaid](https://github.com/badboy/mdbook-mermaid) | latest via mise | MPL-2.0 | Documentation site build (`just docs-serve` / Pages deploy) |
| [LuaJIT](https://github.com/LuaJIT/LuaJIT) | shipped inside the pinned Lunet runtime archive | MIT | The interpreter the Lunet runtime runs |

## Licenses this repository is offered under

Dual-licensed: `LICENSE-MIT` or `LICENSE-APACHE`, at the recipient's option.
Third-party components keep their own licenses; this repository's code is
original except where `THIRD_PARTY.md` records otherwise.
