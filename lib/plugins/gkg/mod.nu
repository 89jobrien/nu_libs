# gkg — Knowledge Graph helpers
# Requires: gkg server running on localhost:27495
#
# Usage:
#   use /Users/joe/dev/nu_libs/lib/plugins/gkg/mod.nu *
#
# Commands:
#   gkg index       — index a repo
#   gkg stats       — get graph stats for a project
#   gkg search      — search symbols in the graph
#   gkg status      — check server reachability and index status
#   gkg list-defs   — list definitions (optionally filtered by type)
#
# The .kgx wiki helpers live in the separate `kgx` plugin.

export use ./gkg.nu *
