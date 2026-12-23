#!/usr/bin/env fish
# ngwg help — print the command reference without resolving Core.

echo "Ngwg — static site generator

Usage: ngwg [--root=DIR] <command> [args]
       ngwg --help | --version

Site
  build [--include-drafts] [--concurrency N]
      Build the site. Drafts and future posts are excluded by default.
  dev [--port N] [--speed KBPS] [--include-drafts] [--concurrency N]
      Start the loopback dev server with live reload. Non-positive --speed disables delay simulation.
  init
      Create ngwg.yaml and a sample post. Existing config files are preserved.
  add [-L TITLE] [-T TAG...] [-C CATEGORY...] [-D YYYY-MM-DD]
      Create a post. Opens the interactive form without arguments; flag mode requires -L.

Plugins
  plugin install <NAME> <URL>    Install a plugin copy; does not edit ngwg.yaml
  plugin install-all             Install declared, theme-required, and default plugins
  plugin list                    List stored plugin copies (alias: ls)
  plugin path                    Print the plugin store directory
  plugin remove <NAME>           Remove a stored copy, not its config declaration (alias: rm)
  plugin update [NAME...]        Update named plugins; without names, update declared plugins
  plugin update-all              Update declared plugins and install missing defaults

Maintenance
  install                        Ensure Core, selected remote theme, and plugins are available
  update [core|theme [NAME...]|plugin [NAME...]]
      Without a target, update existing managed copies. Core and named themes install if missing.
  lock                           Record remote Git plugin and theme commits in ngwg.lock
  clean                          Remove configured public_dir and the project .ngwg/ store

Project option
  --root=DIR                     Project root (default: current directory; requires '=' form)

Logging options (build, dev, add, init, install, update, clean)
  --quiet, -q                    Show errors and warnings only
  --verbose, -V                  Show operation traces

Help options
  --help, -h                     Show this help
  --version, -v                  Show CLI, Core, and Bun versions

build / dev options
  --concurrency N                Concurrent task limit (default: 8; positive integer)
  --include-drafts               Include drafts and future-scheduled posts
  --port N                       Dev server port (default: 4000)
  --speed KBPS                   Simulate response delay; non-positive values disable it

Aliases: new = add; plugins = plugin. With no command, this help is shown."
