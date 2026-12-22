# lib/config.fish — official default sources and the thin Fish-facing wrapper
# around lib/config.ts. Fish does not parse YAML: Bun reads the complete
# document before Core is available.

function ngwg_ensure_root
    if not set -q NGWG_ROOT
        set -x NGWG_ROOT $PWD
    end
end

function ngwg_official_url
    switch $argv[1]
        case core
            echo https://github.com/Ngwgers/Ngwg-core
        case theme
            echo https://github.com/Ngwgers/Ngwg-default-theme
        case files
            echo https://github.com/Ngwgers/Ngwg-files
        case feature
            echo https://github.com/Ngwgers/Ngwg-feature
    end
end

# built-in fallback plugin declarations, one `<name>\t<url>` line each.
# They are applied after user and theme declarations (a declared key always
# wins), so either plugin can be replaced by a third-party implementation.
function ngwg_builtin_plugins
    printf 'files\t%s\n' (ngwg_official_url files)
    printf 'feature\t%s\n' (ngwg_official_url feature)
end

# the CLI's own version (single source of truth — there is no package.json)
function ngwg_cli_version
    echo 0.3.0
end

# expand a `user/repo` shorthand into a full GitHub URL (official org)
function ngwg_normalize_url
    set -l url "$argv[1]"
    if string match -qr '^[\w.-]+/[\w.-]+$' -- "$url"
        echo "https://github.com/Ngwgers/$url"
    else
        echo "$url"
    end
end

# Read one value through the shared Bun YAML reader. This runs before Core
# resolution, so the helper imports only the CLI-owned config module.
function ngwg_read_config_value
    set -l script (ngwg_cli_root)/lib/config.ts
    bun "$script" "$argv[1]" "$NGWG_ROOT" $argv[2..-1]
end

function ngwg_declared_theme_url
    ngwg_read_config_value theme-url "$argv[1]"
end
