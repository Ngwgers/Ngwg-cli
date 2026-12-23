# Ngwg CLI

Ngwg CLI is the Fish command wrapper for Ngwg. It prepares managed Core, theme, and plugin copies; build, dev, and add call the Core API through Bun. Core and CLI have no npm runtime dependencies.

## Quick start

Requirements: Fish 4.8+, Bun with `Bun.YAML`, and Git. `curl` and `tar` are needed for archive sources.

```fish
git clone https://github.com/Ngwgers/Ngwg-cli
mkdir my-site; cd my-site
fish ../Ngwg-cli/bin/ngwg.fish init
fish ../Ngwg-cli/bin/ngwg.fish build
```

## Commands

| Command | Purpose |
| --- | --- |
| `ngwg init` | Create a project configuration and sample post |
| `ngwg build` | Build the complete site |
| `ngwg dev` | Build and serve `public/` on `127.0.0.1` with live reload |
| `ngwg add` | Create a post interactively or with flags |
| `ngwg plugin install|install-all|list|remove|path` | Manage plugin copies |
| `ngwg update [core|theme|plugin]` | Update managed component copies |
| `ngwg lock` | Capture component commits in `ngwg.lock` |
| `ngwg clean` | Remove configured `public_dir` and `.ngwg/` |

`--root=DIR`, `--quiet`, and `--verbose` apply to CLI commands. `dev` also accepts `--port` and `--speed`; the server always binds to `127.0.0.1`.

## Configuration

`theme`, `themes.<name>`, `Ngwg.core-repo-url`, and `plugins.<key>` select component sources. The CLI injects official fallback sources for `files` and `feature`; Core itself has no built-in component locations. See the [configuration guide](https://github.com/Ngwgers/Ngwg-docs/blob/main/configuration.md).

## License

[GPL-3.0](LICENSE)
