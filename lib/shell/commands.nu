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
