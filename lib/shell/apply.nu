# Orchestrates the shared shell: settings, keybindings, hooks, completions.
#
#   use /path/to/nu_libs/lib/shell *
#   shell apply --extra-pwd-hooks [$my_hook] --overrides {history: {max_size: 5000}}
#
# Merge order: nushell defaults -> shared (this module) -> --extra-* -> --overrides.
# Anything the caller sets after `shell apply` wins over all of it. Lists are
# appended and de-duplicated, never replaced; records are merged deeply.
# Safe to call repeatedly (no hook or keybinding accumulation). Holds no secrets.

use ./hooks.nu [nuenv-hook toolkit-hook direnv-hook did-you-mean-hook]
use ./keybindings.nu [shell-keybindings merge-keybindings]
use ./settings.nu shell-settings

const FEATURES = [settings keybindings hooks completions]

# Identity of a hook value, used to drop duplicates across repeated applies.
def hook-key [h: any]: [ nothing -> string ] {
    let t = ($h | describe --detailed | get type)
    if $t == "closure" {
        view source $h
    } else if $t == "record" {
        let c = ($h.code? | default "")
        if ($c | describe) == "closure" { view source $c } else { $c | to nuon --serialize }
    } else if $t == "string" {
        $h
    } else {
        # `into string` rejects records and lists; nuon renders any value.
        $h | to nuon --serialize
    }
}

# Normalise a hook slot (null, single value or list) to a list.
def as-list [v: any]: [ nothing -> list<any> ] {
    if $v == null { return [] }
    # A list of uniform records describes as `table<...>`, so match the detailed type.
    if ($v | describe --detailed | get type) == "list" { $v } else { [$v] }
}

# Append `new` to `existing`, keeping the first occurrence of each hook.
def merge-hooks [existing: any, new: list<any>]: [ nothing -> list<any> ] {
    (as-list $existing | append $new)
    | reduce --fold {seen: [], out: []} {|h, acc|
        let k = (hook-key $h)
        if $k in $acc.seen { $acc } else {
            {seen: ($acc.seen | append $k), out: ($acc.out | append [$h])}
        }
    }
    | get out
}

# [nu_lib] Apply the shared shell configuration to $env.config
export def --env "shell apply" [
    --enable: list<string>              # features to apply (default: all)
    --disable: list<string> = []        # features to skip: settings keybindings hooks completions
    --overrides: record = {}            # deep-merged over $env.config last
    --editor: list<string>              # buffer_editor, e.g. ["zed" "--wait"]
    --extra-keybindings: list<any> = [] # appended by name
    --extra-pwd-hooks: list<any> = []   # appended to env_change.PWD
    --extra-pre-prompt: list<any> = []  # appended to pre_prompt
] {
    let requested = ($enable | default $FEATURES | where {|f| $f not-in $disable })
    let unknown = ($requested | append $disable | where {|f| $f not-in $FEATURES })
    if ($unknown | is-not-empty) {
        error make --unspanned {
            msg: $"unknown shell feature(s): ($unknown | str join ', ')"
            help: $"valid features: ($FEATURES | str join ', ')"
        }
    }
    let on = {|f| $f in $requested }

    mut cfg = $env.config

    if (do $on settings) { $cfg = ($cfg | merge deep (shell-settings)) }
    if $editor != null { $cfg = ($cfg | upsert buffer_editor $editor) }

    let kbs = (if (do $on keybindings) { shell-keybindings } else { [] } | append $extra_keybindings)
    if ($kbs | is-not-empty) {
        $cfg = ($cfg | upsert keybindings (merge-keybindings ($cfg.keybindings? | default []) $kbs))
    }

    let pwd_new = (if (do $on hooks) { [(nuenv-hook) (toolkit-hook) (direnv-hook)] } else { [] } | append $extra_pwd_hooks)
    if ($pwd_new | is-not-empty) {
        let cur = ($cfg.hooks?.env_change?.PWD? | default null)
        $cfg = ($cfg | upsert hooks.env_change.PWD (merge-hooks $cur $pwd_new))
    }

    let pre_new = (if (do $on hooks) { [(direnv-hook --pre-prompt)] } else { [] } | append $extra_pre_prompt)
    if ($pre_new | is-not-empty) {
        let cur = ($cfg.hooks?.pre_prompt? | default null)
        $cfg = ($cfg | upsert hooks.pre_prompt (merge-hooks $cur $pre_new))
    }

    if (do $on hooks) and (($cfg.hooks?.command_not_found? | default null) == null) {
        # a record, not `upsert`: upsert would call a closure value with the row
        let hook = (did-you-mean-hook)
        $cfg = ($cfg | merge deep {hooks: {command_not_found: $hook}})
    }

    # carapace: only fill in a completer that is not already set
    if (do $on completions) and (which carapace | is-not-empty) {
        if (($cfg.completions?.external?.completer? | default null) == null) {
            $cfg = ($cfg | upsert completions.external {
                enable: true
                max_results: ($cfg.completions?.external?.max_results? | default 100)
                completer: {|place| carapace $place.command.0 nushell ...$place.command | from json }
            })
        }
    }

    if ($overrides | is-not-empty) { $cfg = ($cfg | merge deep $overrides) }

    $env.config = $cfg
}
