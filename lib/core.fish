# lib/core.fish — core resolution, environment injection and the bridge to
# the TS command implementations (subcommands/<cmd>/<cmd>.ts) for commands
# fish alone cannot do
# (build/dev/init/add need the core's engine).

function ngwg_cli_root
    realpath (status dirname)/..
end

# URL for the core repo: Ngwg.core-repo-url in ngwg.yaml → official default
function ngwg_core_repo_url
    set -l url (ngwg_read_config_value core-url)
    or return 1
    if test -z "$url"
        set url (ngwg_official_url core)
    end
    ngwg_normalize_url "$url"
end

# URL for the official default theme repo
function ngwg_theme_repo_url
    ngwg_normalize_url (ngwg_official_url theme)
end

# resolve the Ngwg core: $NGWG_CORE → monorepo sibling checkout →
# <root>/.ngwg/core (downloaded when absent). Echoes the directory.
function ngwg_resolve_core
    if set -q NGWG_CORE
        if test -f "$NGWG_CORE/src/index.ts"
            ngwg_trace "using Core from NGWG_CORE=$NGWG_CORE"
            echo $NGWG_CORE
            return 0
        end
        ngwg_error "NGWG_CORE=$NGWG_CORE does not look like a Ngwg-core directory (missing src/index.ts)"
        exit 1
    end
    set -l sibling (realpath (ngwg_cli_root)/../Ngwg-core)
    if test -f "$sibling/src/index.ts"
        ngwg_trace "using Core from development checkout $sibling"
        echo $sibling
        return 0
    end
    set -l store "$NGWG_ROOT/.ngwg/core"
    if test -f "$store/src/index.ts"
        ngwg_trace "using project-managed Core $store"
        echo $store
        return 0
    end
    set -l url (ngwg_core_repo_url)
    ngwg_trace "Core is missing; installing managed copy from $url into $store"
    if not ngwg_store_fetch "$url" "$store" src/index.ts
        ngwg_error "could not fetch $url into $store."
        echo "Set Ngwg.core-repo-url in ngwg.yaml (ngwg init scaffolds it) or NGWG_CORE in the environment to a local core directory." >&2
        exit 1
    end
    echo $store
end

# existing default-theme copy for bare theme names like `theme: pacific`:
# $NGWG_DEFAULT_THEME → project theme store.
# Echoes the directory, or nothing when no copy exists on disk.
function ngwg_default_theme_dir
    set -l candidates
    if set -q NGWG_DEFAULT_THEME
        set -a candidates $NGWG_DEFAULT_THEME
    end
    set -a candidates "$NGWG_ROOT/.ngwg/themes/pacific"
    for c in $candidates
        if test -f "$c/theme.yaml"
            echo $c
            return 0
        end
    end
end

# prepare the configuration and source environment needed by CLI-only
# commands. This intentionally does not resolve or download Core: plugin and
# store management can parse declarations with Bun without loading the engine.
function ngwg_prepare_config
    ngwg_ensure_root
    # Parse once here to fail early on malformed YAML even for CLI-only
    # management commands. The value itself is queried again by commands that
    # need the configured Core or theme source.
    ngwg_read_config_value core-url >/dev/null
    or exit 1
    set -gx NGWG_CORE_REPO_URL (ngwg_core_repo_url)
    # built-in plugin fallbacks: legacy per-plugin env vars win; then export
    # the generic map consumed by the TS bridge and the declaration reader.
    # A key declared in ngwg.yaml / theme.yaml still takes precedence later.
    set -l default_plugins
    for line in (ngwg_builtin_plugins)
        set -l parts (string split \t -- $line)
        set -l name $parts[1]
        set -l url $parts[2]
        set -l env_name NGWG_(string upper $name)_PLUGIN
        if set -q $env_name
            set url $$env_name
        else
            set -gx $env_name $url
        end
        set -a default_plugins (printf '%s\t%s' $name $url)
    end
    if not set -q NGWG_DEFAULT_PLUGINS
        set -gx NGWG_DEFAULT_PLUGINS (printf '%s\n' $default_plugins | string collect)
    end
    set -l theme (ngwg_default_theme_dir)
    if test -n "$theme"
        set -gx NGWG_DEFAULT_THEME "$theme"
    end
end

# prepare everything the TS implementation needs:
# repo URLs (YAML-parsed + normalized), resolved core, default theme and the
# official default plugin sources (env overrides win)
function ngwg_prepare
    ngwg_prepare_config
    set -gx NGWG_CORE (ngwg_resolve_core)
end

# hand a command over to its TS bridge: the sibling .ts of the calling
# main.fish (subcommands/<cmd>/<cmd>.ts), executed by bun
function ngwg_run_ts  # <main.fish path> [args...]
    if not type -q bun
        ngwg_error "bun is required but was not found in PATH"
        exit 1
    end
    set -l ts (string replace -r '\.fish$' '.ts' -- "$argv[1]")
    exec bun "$ts" $argv[2..-1]
end

# restartable variant for the dev daemon. The TS process exits with 75 after
# closing its listener when a plugin source changes; rerun it in the same Fish
# process so the configured port is rebound and the browser can reconnect.
function ngwg_run_ts_restart  # <main.fish path> [args...]
    if not type -q bun
        ngwg_error "bun is required but was not found in PATH"
        exit 1
    end
    set -l ts (string replace -r '\.fish$' '.ts' -- "$argv[1]")
    while true
        bun "$ts" $argv[2..-1]
        set -l code $status
        if test $code -ne 75
            return $code
        end
    end
end
