# [nu_lib] plugins — manage opt-in nu_libs plugins via the `nuplug` generator
#
# `plugins sync` writes <nu config dir>/autoload/nu_libs-plugins.nu, which `use`s each
# enabled plugin by absolute path (Nu `use` is parse-time, so there is no runtime discovery).
# Enable plugins in <nu config dir>/nu_libs.toml. Re-run `plugins sync` after moving the checkout.
# Core never depends on the `nuplug` binary: it is only needed when these commands run.

use ../ui/rich.nu [rich-table]

const PLUGINS_DIR = (path self .)

def nuplug-require [] {
    if (which nuplug | is-empty) {
        error make {
            msg: "`nuplug` is not on PATH"
            help: "install it with: taskit install --path crates/nuplug"
        }
    }
}

def nuplug-repo [] { $PLUGINS_DIR | path dirname | path dirname }
def nuplug-config [] { $nu.default-config-dir | path join "nu_libs.toml" }
def nuplug-loader [] { $nu.default-config-dir | path join "autoload" "nu_libs-plugins.nu" }

def nuplug-call [args: list<string>] {
    nuplug-require
    let r = (^nuplug ...$args | complete)
    let body = ($r.stdout | str trim)
    if ($body | is-empty) {
        error make {msg: $"nuplug failed: ($r.stderr | str trim)"}
    }
    {report: ($body | from json), code: $r.exit_code}
}

def plugins-render [rows: list] {
    $rows
    | each {|r| {name: $r.name, state: $r.state, note: $r.note, source: $r.source} }
    | rich-table --title "plugins"
    | print
}

# [nu_lib] Write the plugin loader for the plugins enabled in nu_libs.toml
export def "plugins sync" [
    --strict  # fail (and write nothing) if any enabled plugin is skipped
] {
    let args = (
        ['sync' '--config' (nuplug-config) '--repo' (nuplug-repo) '--out' (nuplug-loader)]
        | append (if $strict { ['--strict'] } else { [] })
    )
    let r = (nuplug-call $args)
    plugins-render $r.report.plugins
    if $r.code != 0 {
        error make {msg: "plugins sync --strict: some plugins were skipped; loader not written"}
    }
    let state = (if $r.report.loader_changed { "updated" } else { "unchanged" })
    print $"loader ($state): ($r.report.loader_path) (open a new shell to pick it up)"
}

# [nu_lib] Check enabled plugins against this host without writing anything
export def "plugins check" [
    --strict  # exit non-zero if any enabled plugin would be skipped
] {
    let args = (
        ['check' '--config' (nuplug-config) '--repo' (nuplug-repo)]
        | append (if $strict { ['--strict'] } else { [] })
    )
    let r = (nuplug-call $args)
    plugins-render $r.report
    if $r.code != 0 {
        error make {msg: "plugins check --strict: some plugins would be skipped"}
    }
}

# [nu_lib] List bundled and external plugins and whether each is enabled
export def "plugins list" [] {
    let r = (nuplug-call ['list' '--config' (nuplug-config) '--repo' (nuplug-repo)])
    $r.report | rich-table --title "available plugins" | print
}
