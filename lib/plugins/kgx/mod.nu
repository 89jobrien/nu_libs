# kgx — .kgx wiki helpers
#
# Usage:
#   use /Users/joe/dev/nu_libs/lib/plugins/kgx/mod.nu *
#
# Commands:
#   kgx list        — list .kgx wiki entries
#   kgx read        — read a single wiki entry
#   kgx write       — write a wiki entry (creates or overwrites)
#   kgx reindex     — rebuild .kgx/wiki/index.md from disk
#   kgx verify      — check that expected slugs exist in .kgx/wiki/

export use ./kgx.nu *
