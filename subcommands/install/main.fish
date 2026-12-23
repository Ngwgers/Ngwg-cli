#!/usr/bin/env fish
# ngwg install — prepare the managed Core, selected theme, and declared plugins.

source (realpath (status dirname)/../../lib/log.fish)
source (realpath (status dirname)/../../lib/config.fish)
source (realpath (status dirname)/../../lib/store.fish)
source (realpath (status dirname)/../../lib/core.fish)

ngwg_prepare_config
ngwg_take_log_flags $argv >/dev/null

set -l theme (ngwg_read_config_value theme-name)
if test -z "$theme"
    ngwg_error 'ngwg install needs a configured theme; set "theme" in ngwg.yaml, then rerun ngwg install'
    exit 1
end

if not set -q NGWG_CORE
    set -l sibling (realpath (ngwg_cli_root)/../Ngwg-core)
    set -l core_store "$NGWG_ROOT/.ngwg/core"
    if not test -f "$sibling/src/index.ts"; and not test -f "$core_store/src/index.ts"
        set -l url (ngwg_core_repo_url)
        ngwg_trace "installing managed Core from $url"
        if not ngwg_store_fetch "$url" "$core_store" src/index.ts
            ngwg_error "cannot install Core from $url into $core_store; check Ngwg.core-repo-url, then rerun ngwg install"
            exit 1
        end
        ngwg_ok "installed Core → $core_store"
    else
        ngwg_trace "Core is already available from a development checkout or managed store"
    end
end

set -l theme_url (ngwg_declared_theme_url "$theme")
if test -z "$theme_url"; and test "$theme" = pacific
    set theme_url (ngwg_theme_repo_url)
end
if string match -q '/*' -- "$theme"; or string match -q './*' -- "$theme"; or string match -q '../*' -- "$theme" \
    or string match -q '/*' -- "$theme_url"; or string match -q './*' -- "$theme_url"; or string match -q '../*' -- "$theme_url"
    ngwg_trace "theme $theme is a direct local path"
else if test -z "$theme_url"
    ngwg_error "no source is declared for theme '$theme'; add themes.$theme to ngwg.yaml, then rerun ngwg install"
    exit 1
else
    set -l theme_store "$NGWG_ROOT/.ngwg/themes/$theme"
    set -l lock_script (ngwg_cli_root)/lib/component-lock.ts
    set -l locked (bun "$lock_script" get "$NGWG_ROOT" themes "$theme")
    set -l lock_parts (string split \t -- $locked)
    set -l locked_url "$lock_parts[1]"
    set -l locked_commit "$lock_parts[2]"
    if test -n "$locked_commit"; and test "$locked_url" != "$theme_url"
        ngwg_error "theme '$theme' source differs from ngwg.lock; update themes.$theme or run ngwg lock, then rerun ngwg install"
        exit 1
    end
    set -l current_commit (git -C "$theme_store" rev-parse HEAD 2>/dev/null)
    if not test -f "$theme_store/theme.yaml"; or test -n "$locked_commit" -a "$current_commit" != "$locked_commit"
        set -l commit_label "$locked_commit"
        test -n "$commit_label"; or set commit_label none
        ngwg_trace "installing theme '$theme' from $theme_url (locked commit: $commit_label)"
        if not ngwg_store_fetch "$theme_url" "$theme_store" theme.yaml "$locked_commit"
            ngwg_error "cannot install theme '$theme' from $theme_url into $theme_store; check themes.$theme, then rerun ngwg install"
            exit 1
        end
        ngwg_ok "installed theme '$theme' → $theme_store"
    else
        ngwg_trace "theme '$theme' is already installed at $theme_store"
    end
end

set -l plugin_script (ngwg_cli_root)/lib/ngwg-plugins.fish
ngwg_trace "installing missing declared and default plugins"
fish "$plugin_script" install-all "$NGWG_ROOT"
or exit $status

ngwg_info 'components are ready; run `ngwg build`'
