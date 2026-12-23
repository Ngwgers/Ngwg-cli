# lib/store.fish — managed git copies under <root>/.ngwg/ (core, themes).
# Every fetch goes into a temp dir next to the destination and is validated
# before the old copy is replaced, so a failed fetch never destroys anything.

function ngwg_store_valid  # <dir> <rel-path> → 0 when <dir>/<rel-path> exists
    test -e "$argv[1]/$argv[2]"
end

# install the npm dependencies a fetched copy declares: a theme may use npm
# packages at render time (EJS templates resolve them from the theme
# directory), so they must be present before the copy lands. A copy without
# package.json — or without a "dependencies" section (e.g. Core itself) — is
# left alone.
function ngwg_store_install_deps  # <dir>
    set -l dir $argv[1]
    if test -f "$dir/package.json"; and grep -q '"dependencies"' "$dir/package.json" 2>/dev/null
        echo "installing npm dependencies (bun install)…"
        bun install --cwd "$dir"
        or return 1
    end
end

# clone <url> into <dest> (install). Fails when the clone is missing the
# <validate> path. Returns non-zero on failure; dest is untouched then.
function ngwg_store_fetch  # <url> <dest> <validate>
    set -l dest "$argv[2]"
    set -l validate "$argv[3]"
    set -l commit "$argv[4]"
    set -l tmp "$dest.download"
    rm -rf "$tmp"
    mkdir -p (dirname "$dest")
    set -l url (ngwg_normalize_url "$argv[1]")
    if test -n "$commit"
        ngwg_trace "fetching locked commit $commit from $url"
        mkdir -p "$tmp"
        if not git -C "$tmp" init -q; or not git -C "$tmp" remote add origin "$url"; or not git -C "$tmp" fetch --depth 1 origin "$commit"; or not git -C "$tmp" checkout --detach FETCH_HEAD
            rm -rf "$tmp"
            return 1
        end
        git -C "$tmp" remote set-head origin -a >/dev/null 2>&1
    else
        ngwg_trace "cloning $url into $tmp"
        # Keep Git progress visible in default mode; verbose adds the selected URL and destination.
        if not git clone --progress --depth 1 "$url" "$tmp"
            rm -rf "$tmp"
            return 1
        end
    end
    if not ngwg_store_valid "$tmp" "$validate"
        rm -rf "$tmp"
        return 1
    end
    if not ngwg_store_install_deps "$tmp"
        rm -rf "$tmp"
        return 1
    end
    if test -e "$dest"
        rm -rf "$dest"
    end
    mv "$tmp" "$dest"
end

# refresh an existing copy at <dest> from <url>: fetch into <dest>.update,
# validate, then swap. Returns non-zero on failure (old copy stays intact).
function ngwg_store_update  # <url> <dest> <validate>
    set -l url (ngwg_normalize_url "$argv[1]")
    set -l dest "$argv[2]"
    set -l validate "$argv[3]"
    set -l tmp "$dest.update"

    if test -d "$dest"
        set -l origin (ngwg_git_origin "$dest")
        if test "$origin" = "$url"
            ngwg_trace "source URL unchanged for $dest ($url); fetching origin"
            if not git -C "$dest" fetch --prune origin
                return 1
            end
            set -l upstream (git -C "$dest" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)
            if test -z "$upstream"
                set upstream (git -C "$dest" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)
            end
            if test -z "$upstream"
                ngwg_error "cannot update $dest: Git has no upstream branch; rerun ngwg update to clone it from $url"
                return 1
            end
            if not git -C "$dest" merge --ff-only "$upstream"
                ngwg_error "cannot fast-forward $dest from $upstream; check the local checkout, then rerun ngwg update"
                return 1
            end
            if not ngwg_store_valid "$dest" "$validate"
                ngwg_error "updated repository at $dest is missing $validate; check source $url"
                return 1
            end
            ngwg_store_install_deps "$dest"
            return $status
        end
        test -n "$origin"; or set origin none
        ngwg_trace "source URL changed for $dest (origin: $origin; configured: $url); preparing a fresh clone"
    else
        ngwg_trace "no managed copy at $dest; preparing a fresh clone from $url"
    end

    rm -rf "$tmp"
    if not git clone --progress --depth 1 "$url" "$tmp"
        rm -rf "$tmp"
        return 1
    end
    if not ngwg_store_valid "$tmp" "$validate"
        rm -rf "$tmp"
        return 1
    end
    if not ngwg_store_install_deps "$tmp"
        rm -rf "$tmp"
        return 1
    end
    set -l backup "$dest.previous"
    rm -rf "$backup"
    if test -e "$dest"; and not mv "$dest" "$backup"
        rm -rf "$tmp"
        return 1
    end
    mv "$tmp" "$dest"
    or begin
        if test -e "$backup"
            mv "$backup" "$dest" >/dev/null 2>&1
        end
        return 1
    end
    rm -rf "$backup"
end

# the git origin of a store copy, when it has one
function ngwg_git_origin
    git -C "$argv[1]" remote get-url origin 2>/dev/null
end
