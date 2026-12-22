#!/usr/bin/env fish
# ngwg lock records current remote plugin/theme commits in ngwg.lock.

source (realpath (status dirname)/../../lib/config.fish)
source (realpath (status dirname)/../../lib/core.fish)

ngwg_prepare_config
exec bun (ngwg_cli_root)/lib/component-lock.ts lock "$NGWG_ROOT"
