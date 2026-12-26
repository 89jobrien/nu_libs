# Shell hook builders. Each export returns a hook value (a record or closure)
# for the caller to place in $env.config.hooks; nothing here registers a hook
# or touches $env.config at load time. Wiring is done by the shell `apply` step.
#
#   $env.config.hooks.env_change.PWD = [ (nuenv-hook) (toolkit-hook) (direnv-hook) ]
#   $env.config.hooks.pre_prompt = [ (direnv-hook --pre-prompt) ]
#   $env.config.hooks.command_not_found = (did-you-mean-hook)

const NUENV_BLOCKED = ($nu.cache-dir | path join 'nuenv' 'blocked.txt')

def get-blocked []: [ nothing -> list<string> ] {
    if ($NUENV_BLOCKED | path exists) {
        open $NUENV_BLOCKED | lines | where { $in | str length | $in > 0 }
    } else {
        []
    }
}

# [nu_lib] PWD-change hook: auto-source ./.env.nu on cd unless its hash is blocked
export def nuenv-hook []: [ nothing -> record<condition: closure, code: string> ] {
    {
        condition: {|_, after| $after | path join '.env.nu' | path exists }
        code: $"
            let blocked = if \('($NUENV_BLOCKED)' | path exists\) {
                open ($NUENV_BLOCKED) | lines | where { \($in | str length\) > 0 }
            } else {
                []
            }

            let hash = \(open --raw .env.nu | hash sha256\)

            if $hash in $blocked {
                print $'\(ansi yellow_bold\)[nuenv]\(ansi reset\) \(ansi purple\)\('.env.nu' | path expand\)\(ansi reset\) is blocked — run nuenv allow to re-enable'
            } else {
                print $'\(ansi yellow_bold\)[nuenv]\(ansi reset\) loading \(ansi purple\)\('.env.nu' | path expand\)\(ansi reset\)'
                source .env.nu
            }
        "
    }
}

def nuenv-log [msg: string, color: string] {
    print $'[(ansi $color)nuenv(ansi reset)] (ansi purple)(".env.nu" | path expand)(ansi reset) ($msg)'
}

def check-env-file [] {
    if not (".env.nu" | path exists) {
        error make --unspanned {
            msg: $"(ansi red_bold)env file not found(ansi reset)"
            help: $"no (ansi yellow).env.nu(ansi reset) in (ansi purple)(pwd)(ansi reset)"
        }
    }
}

# [nu_lib] Remove ./.env.nu from the nuenv block list (re-enables auto-loading)
export def "nuenv allow" [] {
    check-env-file
    let blocked = get-blocked
    let hash = open --raw .env.nu | hash sha256
    if $hash not-in $blocked {
        nuenv-log "is not blocked (already auto-loads)" "yellow_bold"
        return
    }
    $blocked | where { $in != $hash } | str join "\n" | save --force $NUENV_BLOCKED
    nuenv-log "has been unblocked — will auto-load on next cd" "green_bold"
}

# [nu_lib] Block ./.env.nu from auto-loading (by content hash)
export def "nuenv disallow" [] {
    check-env-file
    let blocked = get-blocked
    let hash = open --raw .env.nu | hash sha256
    if $hash in $blocked {
        nuenv-log "is already blocked" "yellow_bold"
        return
    }
    mkdir ($NUENV_BLOCKED | path dirname)
    $hash | $in + "\n" out>> $NUENV_BLOCKED
    nuenv-log "has been blocked — will not auto-load" "red_bold"
}

# [nu_lib] PWD-change hook: load ./toolkit.nu as an overlay with a prefix on cd
export def toolkit-hook [
    --name: string = "tk"
    --color: string = "yellow_bold"
]: [ nothing -> record<condition: closure, code: string> ] {
    {
        condition: {|_, after| $after | path join 'toolkit.nu' | path exists }
        code: $"
            print $'[\(ansi ($color)\)toolkit\(ansi reset\)] loading \(ansi purple\)toolkit.nu\(ansi reset\) as overlay'
            overlay use --prefix toolkit.nu as ($name)
        "
    }
}

# [nu_lib] Hook closure that loads the direnv environment. Use the default form
# in env_change.PWD (takes before/after) and --pre-prompt in pre_prompt.
export def direnv-hook [--pre-prompt] {
    if $pre_prompt {
        {||
            if (which direnv | is-empty) { return }
            direnv export json
            | if ($in | is-empty) { null } else { from json | load-env }
        }
    } else {
        {|before, after|
            if (which direnv | is-empty) { return }
            direnv export json
            | if ($in | is-empty) { null } else { from json | load-env }
        }
    }
}

# [nu_lib] command_not_found hook: suggest the 3 closest command names on PATH
export def did-you-mean-hook [] {
    {|cmd|
        let commands_in_path = (
            if ($nu.os-info.name == windows) {
                $env.Path | each {|directory|
                    if ($directory | path exists) {
                        let cmd_exts = (
                            $env.PATHEXT | str lowercase | split row ';' | str trim --char .
                        )
                        ls $directory
                        | get name
                        | path parse
                        | where {|it|
                            $cmd_exts | any {|ext| $ext == ($it.extension | str lowercase)}
                        }
                        | get stem
                    }
                }
            } else {
                $env.PATH | each {|directory|
                    if ($directory | path exists) {
                        ls $directory
                        | get name
                        | path parse
                        | update parent ""
                        | path join
                    }
                }
            }
            | flatten
            | wrap cmd
        )

        let closest_commands = (
            $commands_in_path
            | insert distance {|it| $it.cmd | str distance $cmd}
            | uniq
            | sort-by distance
            | get cmd
            | first 3
        )

        let pretty_commands = (
            $closest_commands | each {|cmd|
                $"    (ansi {fg: "default" attr: "di"})($cmd)(ansi reset)"
            }
        )

        $"\ndid you mean?\n($pretty_commands | str join "\n")"
    }
}
