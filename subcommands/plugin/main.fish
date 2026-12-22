#!/usr/bin/env fish
# ngwg plugin — plugin store management, handled entirely by the CLI's
# ngwg-plugins.fish script. Declaration parsing uses Bun's YAML runtime and
# does not require resolving or downloading Core.

source (realpath (status dirname)/../../lib/log.fish)
source (realpath (status dirname)/../../lib/config.fish)
source (realpath (status dirname)/../../lib/store.fish)
source (realpath (status dirname)/../../lib/core.fish)

ngwg_prepare_config

set -l rest
for a in $argv
    switch $a
        case ls
            set -a rest list
        case rm
            set -a rest remove
        case '*'
            set -a rest $a
    end
end

exec fish (ngwg_cli_root)/lib/ngwg-plugins.fish $rest $NGWG_ROOT
