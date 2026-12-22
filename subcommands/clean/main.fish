#!/usr/bin/env fish
# ngwg clean — remove the configured build output and the .ngwg/ directory.

source (realpath (status dirname)/../../lib/log.fish)
source (realpath (status dirname)/../../lib/config.fish)
source (realpath (status dirname)/../../lib/core.fish)

ngwg_ensure_root
ngwg_take_log_flags $argv >/dev/null
ngwg_run_ts (status filename) $argv
