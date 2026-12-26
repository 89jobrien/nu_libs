# Session guard: detect config/env drift against a recorded baseline.
#
# Opt-in, load by path (not re-exported by lib/shell/mod.nu):
#   use lib/shell/session-guard.nu *
#
# Nothing is hardcoded: the caller supplies the files to hash, the env keys that
# must be set, and where the baseline lives. Baseline schema: {timestamp, files}
# where `files` maps file BASENAME -> sha256. Two checked files with the same
# basename therefore collide; pass distinctly named files.
#
#   session-guard-baseline --files [$a $b] --baseline-path $p   # record / refresh
#   session-guard-report --files [$a $b] --required-env-keys [FOO] --baseline-path $p

def require-arg [value: any, name: string] {
    if $value == null {
        error make --unspanned {msg: $"session-guard: --($name) is required"}
    }
}

# [nu_lib] Record file hashes to a baseline. Re-run after intentional edits.
export def session-guard-baseline [
    --files: list<path>        # files to hash; missing files are skipped
    --baseline-path: path      # where the baseline JSON is written
]: [ nothing -> record ] {
    require-arg $files "files"
    require-arg $baseline_path "baseline-path"

    let hashes = (
        $files
        | where {|f| $f | path exists }
        | each {|f| {($f | path basename): (open --raw $f | hash sha256)} }
        | reduce --fold {} {|item, acc| $acc | merge $item }
    )
    let baseline = {
        timestamp: (date now | format date "%Y-%m-%dT%H:%M:%S")
        files: $hashes
    }

    mkdir ($baseline_path | path dirname)
    $baseline | to json | save --force $baseline_path
    $baseline
}

# [nu_lib] Return drift and missing-env findings as records (empty list when clean).
export def session-guard-check [
    --files: list<path>                   # files to compare against the baseline
    --required-env-keys: list<string>     # env vars that must be set
    --baseline-path: path                 # baseline written by session-guard-baseline
    --baseline-command: string = "session-guard-baseline"  # named in the no-baseline hint
]: [ nothing -> table ] {
    require-arg $files "files"
    require-arg $baseline_path "baseline-path"

    if not ($baseline_path | path exists) {
        return [{kind: no-baseline, subject: $baseline_path, detail: $"no baseline found; run ($baseline_command)"}]
    }

    let baseline = (open --raw $baseline_path | from json)
    let drift = (
        $files
        | where {|f| $f | path exists }
        | each {|f|
            let name = ($f | path basename)
            let now = (open --raw $f | hash sha256)
            let was = ($baseline.files? | default {} | get -o $name)
            if $was == null {
                {kind: untracked, subject: $name, detail: "not in baseline"}
            } else if $was != $now {
                {kind: drift, subject: $name, detail: "hash changed"}
            }
        }
        | compact
    )
    let missing = (
        $required_env_keys
        | default []
        | where {|k| ($env | get -o $k) == null }
        | each {|k| {kind: missing-env, subject: $k, detail: "not set"} }
    )

    $drift | append $missing
}

# [nu_lib] Print findings from session-guard-check; silent when clean.
export def session-guard-report [
    --files: list<path>
    --required-env-keys: list<string>
    --baseline-path: path
    --baseline-command: string = "session-guard-baseline"
]: [ nothing -> nothing ] {
    let findings = (
        session-guard-check --files $files --required-env-keys $required_env_keys --baseline-path $baseline_path --baseline-command $baseline_command
    )
    for f in $findings {
        print $"[session-guard] ($f.kind | str uppercase): ($f.subject) - ($f.detail)"
    }
}
