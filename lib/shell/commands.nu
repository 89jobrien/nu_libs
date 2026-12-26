# Reusable shell commands. Machine-specific aliases, secrets, PATH, and hooks stay local.

# [nu_lib] Create a directory and cd into it
export def --env mkcd [dir: string] {
    mkdir $dir
    cd $dir
}

# [nu_lib] List the current directory by size, largest first
export def dirsize [] {
    ls | select name size type | sort-by size -r
}

# [nu_lib] Read an environment variable by name
export def --env get-env [name: string] { $env | get $name }

# [nu_lib] Set an environment variable by name
export def --env set-env [name: string, value: any] { load-env { $name: $value } }

# [nu_lib] Unset an environment variable by name
export def --env unset-env [name: string] { hide-env $name }

# [nu_lib] Load the direnv environment for the current directory
export def --env sync-direnv [] {
    if (which direnv | is-empty) { return }
    direnv export json
    | if ($in | is-empty) { null } else { from json | load-env }
}

# [nu_lib] Run go with GOBIN defaulting to ~/go/bin
export def --wrapped go [...args: string] {
    let gobin = ($env.GOBIN? | default ($env.HOME | path join "go/bin"))
    with-env { GOBIN: $gobin } { ^go ...$args }
}

# [nu_lib] Stream logs from every pod matching a pattern (requires stern)
export def klogs [pattern: string = "."] {
    if (which stern | is-empty) { error make { msg: "stern not found" } }
    ^stern $pattern -A
}

# [nu_lib] Run git using the gh CLI as the credential helper
export def --wrapped _git_gh [
    --gh-bin: string = "gh"
    ...args: string
] {
    ^git -c credential.helper= -c $"credential.helper=!($gh_bin) auth git-credential" ...$args
}

# [nu_lib] Browse navi .cheat files as `description -> command`, optionally filtered
export def cheat [
    filter?: string                # case-insensitive match on tag, description or command
    --dir(-d): string              # cheat directory (default ~/.local/share/navi/cheats/personal)
] {
    let cheats_dir = ($dir | default ($env.HOME | path join ".local/share/navi/cheats/personal"))

    if not ($cheats_dir | path exists) {
        print $"(ansi yellow)No cheat directory at ($cheats_dir).(ansi reset)"
        return
    }

    let files = (ls $cheats_dir | where name =~ '\.cheat$' | get name | sort)

    # navi .cheat format:
    #   % tag1, tag2   section header (tags)
    #   # description  entry description
    #   command        the command
    let rows = (
        $files | each {|file|
            mut tags = ($file | path basename | str replace ".cheat" "")
            mut desc = ""
            mut results = []

            for line in (open $file | lines) {
                let t = ($line | str trim)
                if ($t | str starts-with "% ") {
                    $tags = ($t | str replace "% " "" | str trim)
                } else if ($t | str starts-with "# ") {
                    $desc = ($t | str replace "# " "" | str trim)
                } else if ($t | is-not-empty) and not ($t | str starts-with ";") {
                    $results ++= [{ tags: $tags, description: $desc, command: $t }]
                    $desc = ""
                }
            }
            $results
        }
        | flatten
    )

    let filtered = if ($filter | default "" | is-empty) {
        $rows
    } else {
        let f = ($filter | str lowercase)
        $rows | where {|r|
            [
                ($r.tags | str lowercase | str contains $f)
                ($r.description | str lowercase | str contains $f)
                ($r.command | str lowercase | str contains $f)
            ] | any { $in }
        }
    }

    if ($filtered | is-empty) {
        print $"(ansi yellow)No matches for '($filter)'.(ansi reset)"
        return
    }

    for sec in ($filtered | get tags | uniq) {
        print $"(ansi cyan_bold)── ($sec) ──(ansi reset)"
        $filtered | where tags == $sec | each {|r|
            print $"  (ansi green)($r.description)(ansi reset)"
            print $"    (ansi dark_gray)($r.command)(ansi reset)"
        }
        print ""
    }
}
