#!/usr/bin/env nu
# Verify core loads alone, and that every bundled plugin loads on top of core.
# Each target is loaded in a fresh `nu --no-config-file` so a parse failure in one
# cannot hide another. Run by file path: nu --no-config-file lib/plugins/validate-load.nu

const HERE = (path self .)

def load-check [label: string, code: string] {
    let r = (^$nu.current-exe --no-config-file -c $code | complete)
    {target: $label, ok: ($r.exit_code == 0), error: ($r.stderr | str trim)}
}

def main [] {
    let repo = ($HERE | path dirname | path dirname)
    let core = (load-check "core" $"use \"($repo)/lib/mod.nu\" *")
    let plugins = (
        ls ($repo | path join lib plugins)
        | where type == dir
        | get name
        | each {|d|
            load-check ($d | path basename) $"use \"($repo)/lib/mod.nu\" *; use \"($d)/mod.nu\" *"
        }
    )
    let rows = ([$core] | append $plugins)
    print ($rows | select target ok error)
    if ($rows | any {|r| not $r.ok }) {
        error make {msg: "plugin load validation failed"}
    }
}
