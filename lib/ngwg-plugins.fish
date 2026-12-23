#!/usr/bin/env fish
# ngwg-plugins.fish — Ngwg plugin management (lib/ of Ngwg-cli).
#
# Plugins are declared by URL in ngwg.yaml / theme.yaml. This script fetches
# remote repos, precompiles when needed and installs them into the local
# plugin store (<project>/.ngwg/plugins or $NGWG_PLUGIN_DIR). It never talks
# to npm — the plugin store is just plain directories.
#
# Usage:
#   ngwg-plugins.fish install <name> <url> [project-root]
#   ngwg-plugins.fish install-all [project-root]     # everything in the configs + built-in fallbacks
#   ngwg-plugins.fish update <name> [project-root]   # re-fetch an installed plugin
#   ngwg-plugins.fish update-all [project-root]      # re-fetch installed ones; install missing built-in fallbacks
#   ngwg-plugins.fish list [project-root]
#   ngwg-plugins.fish remove <name> [project-root]
#   ngwg-plugins.fish path [project-root]            # print the plugin store

set -l script_dir (status dirname)

function trace
    test "$NGWG_LOG_LEVEL" = verbose; or return 0
    echo "ngwg: · $argv"
end

function plugin_store
    if set -q NGWG_PLUGIN_DIR
        echo $NGWG_PLUGIN_DIR
    else
        set -l root $argv[1]
        test -z "$root"; and set root .
        echo (realpath $root)/.ngwg/plugins
    end
end

# plugin_path <name> <project-root>: resolve one managed plugin directory.
# Plugin declaration keys are directory names, not paths.  Keeping the key to
# one path segment prevents install/update/remove from escaping the store via
# `..`, absolute paths, or nested directories.
function plugin_path
    set -l name $argv[1]
    set -l root $argv[2]
    if test -z "$name"; or test "$name" = "."; or test "$name" = ".."; or string match -q '*/*' -- "$name"
        fail "invalid plugin name '$name' (must be a single path segment)"
    end
    echo (plugin_store $root)/$name
end

# Resolve explicitly relative local sources against the requested site root.
# Core uses the project root for ./ and ../ declarations; management commands
# must use the same base even when invoked from another working directory.
function plugin_source_url  # <url> <project-root>
    set -l url "$argv[1]"
    set -l root "$argv[2]"
    if string match -q './*' -- "$url"; or string match -q '../*' -- "$url"
        echo "$root/$url"
    else
        echo "$url"
    end
end

function fail
    echo "ngwg-plugins: $argv[1]" >&2
    exit 1
end

# fetch_plugin <name> <url> <dest> [replace]
# With "replace" an already-installed plugin is re-fetched: the new copy is
# built in a temp dir first, so a failed fetch leaves the old install intact.
function fetch_plugin
    set -l name $argv[1]
    set -l url $argv[2]
    set -l dest $argv[3]
    set -l replace $argv[4]
    set -l commit $argv[5]

    if test -d "$dest"; and test -z "$replace"
        echo "plugin '$name' already installed at $dest"
        return 0
    end

    mkdir -p (dirname $dest)
    set -l tmp (mktemp -d)/$name

    if test -n "$commit"
        # A lock entry names an exact commit. Fetch it directly so a build
        # never silently substitutes the current default branch.
        if string match -qr '^[\w.-]+/[\w.-]+$' -- "$url"
            set url "https://github.com/$url"
        end
        mkdir -p "$tmp"
        git init -q "$tmp"; or fail "could not initialize plugin checkout for '$name'"
        git -C "$tmp" fetch --depth 1 "$url" "$commit" 2>/dev/null
        or fail "could not fetch locked commit $commit for plugin '$name' from $url"
        git -C "$tmp" checkout --detach FETCH_HEAD >/dev/null 2>&1
        or fail "could not check out locked commit $commit for plugin '$name'"
    else
    switch $url
        case 'file://*'
            set -l src (string replace 'file://' '' -- $url)
            test -d "$src"; or fail "local plugin '$name' not found: $src"
            cp -r "$src" "$tmp"
            or fail "could not copy local plugin $url"
        case 'https://*' 'http://*'
            if string match -q '*.tar.gz' $url; or string match -q '*.tgz' $url; or string match -q '*/archive/*' $url
                mkdir -p $tmp
                curl -fsSL "$url" | tar -xz --strip-components=1 -C $tmp
                or fail "could not download $url"
            else if string match -q '*.git' $url; or string match -q 'https://github.com/*' $url; or string match -q 'https://gitlab.com/*' $url; or string match -q 'https://*/*.git/*' $url
                git clone --depth 1 "$url" "$tmp" 2>/dev/null
                or fail "could not clone $url"
            else
                fail "unsupported remote plugin URL: $url (use a .git repo, a tarball, or a local path)"
            end
        case 'git@*'
            git clone --depth 1 "$url" "$tmp" 2>/dev/null
            or fail "could not clone $url"
        case '*/*'
            # local path (relative to CWD)
            test -d "$url"; or fail "local plugin '$name' not found: $url"
            cp -r "$url" "$tmp"
            or fail "could not copy local plugin $url"
        case '*'
            # 'user/repo' shorthand → GitHub
            git clone --depth 1 "https://github.com/$url" "$tmp" 2>/dev/null
            or fail "could not clone https://github.com/$url"
    end
    end

    precompile "$tmp"
    mkdir -p (dirname $dest)
    set -l backup
    if test -e "$dest"
        set backup (mktemp -d)
        mv "$dest" "$backup/original"
        or begin
            rm -rf "$backup"
            fail "could not stage existing plugin '$name' for replacement"
        end
    end
    if not mv "$tmp" "$dest"
        if test -n "$backup"; and test -e "$backup/original"
            mv "$backup/original" "$dest" >/dev/null 2>&1
        end
        test -n "$backup"; and rm -rf "$backup"
        fail "could not install plugin '$name'"
    end
    test -n "$backup"; and rm -rf "$backup"
    rm -rf (dirname $tmp)
    echo "installed plugin '$name' → $dest"
end

# precompile <dir>: run the plugin's build.fish when present, or `bun install`
# when it declares dependencies. Entry .ts files need no build step — Bun runs
# TypeScript directly.
function precompile
    set -l dir $argv[1]
    if test -f "$dir/build.fish"
        echo "precompiling plugin (build.fish)…"
        fish "$dir/build.fish"
        or fail "plugin build.fish failed"
    else if test -f "$dir/package.json"; and grep -q '"dependencies"' "$dir/package.json" 2>/dev/null
        echo "precompiling plugin (bun install)…"
        bun install --cwd "$dir"
        or fail "bun install failed for plugin"
    end
end

function is_installed
    set -l name $argv[1]
    set -l root $argv[2]
    test -f (plugin_path "$name" "$root")/ngwg-plugin.yaml
end

# resolve plugin declarations from ngwg.yaml + theme.yaml via the helper
# (status dirname, not the top-level $script_dir: function-local scope does
# not see it, and this function is also called from other functions).
# plugin-urls.ts is plain Bun (runtime YAML); only NGWG_DEFAULT_THEME matters.
function read_declarations
    set -l root $argv[1]
    bun (realpath (status dirname))/plugin-urls.ts (realpath $root)
    or fail "could not read plugin declarations from $root"
end

# declared_url <name> <root>: print the URL a plugin is declared with in
# ngwg.yaml / theme.yaml (empty output when it is not declared anywhere)
function declared_url
    set -l name $argv[1]
    set -l root $argv[2]
    for line in (read_declarations $root)
        set -l parts (string split \t -- $line)
        if test "$parts[2]" = "$name"
            echo $parts[3]
            return
        end
    end
end

# declared_scope <name> <root>: print the scope (user / theme-required /
# theme-optional / default) a plugin is declared with (empty when unknown)
function declared_scope
    set -l name $argv[1]
    set -l root $argv[2]
    for line in (read_declarations $root)
        set -l parts (string split \t -- $line)
        if test "$parts[2]" = "$name"
            echo $parts[1]
            return
        end
    end
end

set -l cmd $argv[1]
set -l rest $argv[2..]

switch $cmd
    case install
        set -l name $rest[1]
        set -l url $rest[2]
        set -l root $rest[3]
        set -l commit $rest[4]
        test -z "$root"; and set root .
        test -n "$name"; or fail "usage: ngwg-plugins.fish install <name> <url> [project-root]"
        set -l target (plugin_path "$name" "$root")
        set -l replace
        if test -n "$commit"; and test -d "$target"
            set replace replace
        end
        fetch_plugin "$name" (plugin_source_url "$url" "$root") "$target" "$replace" "$commit"

    case install-all
        set -l root $rest[1]
        test -z "$root"; and set root .
        for line in (read_declarations $root)
            set -l parts (string split \t -- $line)
            set -l scope $parts[1]
            set -l name $parts[2]
            set -l url $parts[3]
            trace "plugin declaration: $scope '$name' from $url"
            switch $scope
                case user theme-required default
                    set -l lock_script (realpath (status dirname))/component-lock.ts
                    set -l locked (bun "$lock_script" get "$root" plugins "$name")
                    set -l lock_parts (string split \t -- $locked)
                    set -l locked_url "$lock_parts[1]"
                    set -l locked_commit "$lock_parts[2]"
                    if test -n "$locked_commit"; and test "$locked_url" != "$url"
                        fail "plugin '$name' source differs from ngwg.lock; update its declaration or run ngwg lock"
                    end
                    set -l target (plugin_path "$name" "$root")
                    set -l replace
                    if test -n "$locked_commit"; and test -d "$target"
                        set replace replace
                    end
                    fetch_plugin "$name" (plugin_source_url "$url" "$root") "$target" "$replace" "$locked_commit"
                case theme-optional
                    if not is_installed "$name" "$root"
                        if test "$NGWG_LOG_LEVEL" != quiet
                            echo "Optional plugin '$name' is available for an enhanced theme experience ($url)."
                            echo "  → fish $script_dir/ngwg-plugins.fish install $name \"$url\""
                        end
                    end
            end
        end

    case update
        set -l name $rest[1]
        set -l root $rest[2]
        test -z "$root"; and set root .
        test -n "$name"; or fail "usage: ngwg-plugins.fish update <name> [project-root]"
        set -l url (declared_url "$name" $root)
        test -n "$url"; or fail "plugin '$name' has no URL declared in ngwg.yaml / theme.yaml — update the declaration first"
        set url (plugin_source_url "$url" "$root")
        set -l target (plugin_path "$name" "$root")
        if test -d "$target"
            fetch_plugin "$name" "$url" "$target" replace
        else if test (declared_scope "$name" $root) = default
            # built-in fallbacks can be installed explicitly even when the
            # config does not mention them
            fetch_plugin "$name" "$url" "$target"
        else
            fail "plugin '$name' is not installed (try: ngwg plugin install-all)"
        end

    case update-all
        set -l root $rest[1]
        test -z "$root"; and set root .
        set -l updated 0
        for line in (read_declarations $root)
            set -l parts (string split \t -- $line)
            set -l scope $parts[1]
            set -l name $parts[2]
            set -l url (plugin_source_url "$parts[3]" "$root")
            set -l target (plugin_path "$name" "$root")
            trace "plugin update candidate: $scope '$name' from $url (store: $target)"
            if test "$scope" = theme-optional
                trace "skip theme-optional plugin '$name': it is not enabled in ngwg.yaml"
                continue
            end
            if test -d "$target"
                fetch_plugin "$name" "$url" "$target" replace
                set updated (math $updated + 1)
            else if test "$scope" = default
                # built-in fallbacks are required even when the config does
                # not mention them: detect and install the missing copy
                fetch_plugin "$name" "$url" "$target"
                set updated (math $updated + 1)
            else
                echo "plugin '$name' ($scope) is not installed — skipped"
            end
        end
        if test $updated -eq 0
            echo "(nothing to update: no declared plugin is installed)"
        end

    case list
        set -l root $rest[1]
        test -z "$root"; and set root .
        set -l store (plugin_store $root)
        if test -d "$store"
            for dir in $store/*/
                set -l manifest $dir/ngwg-plugin.yaml
                if test -f "$manifest"
                    set -l pname (grep -E '^name:' "$manifest" | head -n1 | string replace -r '^name:\s*' '')
                    set -l pver (grep -E '^version:' "$manifest" | head -n1 | string replace -r '^version:\s*' '')
                    echo (basename $dir)"  ($pname $pver)"
                else
                    echo (basename $dir)"  (no manifest)"
                end
            end
        else
            echo "(plugin store is empty: $store)"
        end

    case remove
        set -l name $rest[1]
        set -l root $rest[2]
        test -z "$root"; and set root .
        set -l target (plugin_path "$name" "$root")
        test -d "$target"; or fail "plugin '$name' is not installed"
        rm -rf "$target"
        echo "removed plugin '$name'"

    case path
        set -l root $rest[1]
        test -z "$root"; and set root .
        plugin_store $root

    case '*'
        echo "usage: ngwg-plugins.fish {install|install-all|update|update-all|list|remove|path} [args]"
        echo "  install <name> <url> [root]   fetch & install one plugin"
        echo "  install-all [root]            install declared plugins and missing built-in fallbacks"
        echo "  update <name> [root]          re-fetch an installed plugin from its declared URL"
        echo "  update-all [root]             re-fetch installed plugins; install missing built-in fallbacks"
        echo "  list [root]                   list installed plugins"
        echo "  remove <name> [root]          remove an installed plugin"
        echo "  path [root]                   print the plugin store directory"
        exit 2
end
