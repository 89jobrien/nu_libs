# age file encryption wrappers. Needs the `age` and `age-keygen` binaries on PATH.
# Key material is never read, echoed or returned: identities are passed by path only.
#
#   use lib/data/age.nu *
#   age-keygen-new ~/.config/age/key.txt            # prints the public recipient
#   age-encrypt secrets.env --recipient [age1...]   # writes secrets.env.age
#   age-decrypt secrets.env.age --identity ~/.config/age/key.txt

def require-bin [name: string] {
    if (which $name | is-empty) {
        error make {msg: $"($name) not found on PATH"}
    }
}

def refuse-overwrite [dest: path, force: bool] {
    if ($dest | path exists) and (not $force) {
        error make {msg: $"($dest) already exists; pass --force to overwrite"}
    }
}

# [nu_lib] Encrypt a file with age to one or more recipients; returns the output path
export def age-encrypt [
    path: path                          # file to encrypt
    --recipient (-r): list<string> = [] # age public keys (age1...) or ssh public keys
    --recipients-file (-R): path        # file of recipients, one per line
    --out (-o): path                    # output path (default: <path>.age)
    --force (-f)                        # overwrite an existing output file
]: [ nothing -> path ] {
    require-bin age
    let src = ($path | path expand)
    if not ($src | path exists) { error make {msg: $"($src) does not exist"} }

    let rflags = ($recipient | each {|r| ["-r" $r] } | flatten)
    let rfile = (if $recipients_file == null { [] } else { ["-R" ($recipients_file | path expand)] })
    if ($rflags | is-empty) and ($rfile | is-empty) {
        error make {msg: "no recipients: pass --recipient and/or --recipients-file"}
    }

    let dest = (if $out == null { $"($src).age" } else { $out | path expand })
    refuse-overwrite $dest $force

    let r = (do { ^age ...$rflags ...$rfile --output $dest $src } | complete)
    if $r.exit_code != 0 {
        # age leaves no partial output on failure, but remove any stub just in case.
        if ($dest | path exists) and ((ls -D $dest | get size | first) == 0b) { rm $dest }
        error make {msg: $"age failed: ($r.stderr | str trim)"}
    }
    $dest
}

# [nu_lib] Decrypt an age file with an identity file; returns the output path
export def age-decrypt [
    path: path                  # .age file to decrypt
    --identity (-i): path       # identity (private key) file; never read by this command
    --out (-o): path            # output path (default: <path> without the .age suffix)
    --force (-f)                # overwrite an existing output file
]: [ nothing -> path ] {
    require-bin age
    if $identity == null { error make {msg: "pass --identity <key file>"} }
    let src = ($path | path expand)
    if not ($src | path exists) { error make {msg: $"($src) does not exist"} }

    let dest = (if $out != null {
        $out | path expand
    } else if ($src | str ends-with ".age") {
        $src | str replace --regex '\.age$' ''
    } else {
        error make {msg: "cannot derive an output name from a path without .age; pass --out"}
    })
    refuse-overwrite $dest $force

    let r = (do { ^age --decrypt --identity ($identity | path expand) --output $dest $src } | complete)
    if $r.exit_code != 0 {
        if ($dest | path exists) and ((ls -D $dest | get size | first) == 0b) { rm $dest }
        error make {msg: $"age failed: ($r.stderr | str trim)"}
    }
    $dest
}

# [nu_lib] Generate an age identity file (mode 0600) and return its public recipient
export def age-keygen-new [
    path: path          # where to write the identity file
    --force (-f)        # overwrite an existing identity file
]: [ nothing -> string ] {
    require-bin age-keygen
    let dest = ($path | path expand)
    refuse-overwrite $dest $force
    if $force and ($dest | path exists) { rm $dest }
    mkdir ($dest | path dirname)

    let r = (do { ^age-keygen --output $dest } | complete)
    if $r.exit_code != 0 {
        error make {msg: $"age-keygen failed: ($r.stderr | str trim)"}
    }
    # age-keygen reports "Public key: age1..." on stderr; only the public part is returned.
    $r.stderr | lines | where {|l| $l starts-with "Public key:" } | first | str replace "Public key: " "" | str trim
}
