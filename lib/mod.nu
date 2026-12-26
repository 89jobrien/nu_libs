# nu_libs — top-level module (core only)
# Usage:
#   use lib/mod.nu *          # load core categories into current scope
#   use lib/git *             # load one category
#   use lib/git/git_gone.nu * # load one file
#
# Plugins (doob, gkg, hooks, rust, misc, workspace, ai, extensions) are opt-in:
# enable them in <nu config dir>/nu_libs.toml, then run `plugins sync`.
# See docs/plugins.md.

export use ./git/mod.nu *
export use ./net/mod.nu *
export use ./fs/mod.nu *
export use ./data/mod.nu *
export use ./ui/mod.nu *
export use ./std/mod.nu *
export use ./shell/mod.nu *
export use ./task/mod.nu *
export use ./sys/mod.nu *
export use ./plugins/mod.nu *
