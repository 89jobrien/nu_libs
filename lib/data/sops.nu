# sops wrappers using age recipients. Needs the `sops` binary on PATH.
# Identity files are handed to sops by path (SOPS_AGE_KEY_FILE, set for the child
# process only); key material is never read or returned here.
#
#   use lib/data/sops.nu *
#   sops-encrypt secrets.yaml --recipient [age1...]          # writes secrets.enc.yaml
#   sops-decrypt secrets.enc.yaml --identity ~/.config/age/key.txt            # returns plaintext
#   sops-decrypt secrets.enc.yaml --identity ... --out secrets.yaml

def require-sops [] {
    if (which sops | is-empty) { error make {msg: "sops not found on PATH"} }
}

def enc-name [src: path]: [ nothing -> path ] {
    let p = ($src | path parse)
    let ext = (if ($p.extension | is-empty) { "" } else { $".($p.extension)" })
    $p.parent | path join $"($p.stem).enc($ext)"
}

# [nu_lib] Encrypt a structured file (yaml/json/env/ini) with sops to age recipients; returns the output path
export def sops-encrypt [
    path: path                          # plaintext file
    --recipient (-r): list<string>      # age public keys (age1...)
    --out (-o): path                    # output path (default: <name>.enc.<ext>)
    --input-type: string                # force sops input type (yaml, json, dotenv, ini, binary)
    --force (-f)                        # overwrite an existing output file
]: [ nothing -> path ] {
    require-sops
    let src = ($path | path expand)
    if not ($src | path exists) { error make {msg: $"($src) does not exist"} }
    if ($recipient | default [] | is-empty) { error make {msg: "no recipients: pass --recipient [age1...]"} }

    let dest = (if $out == null { enc-name $src } else { $out | path expand })
    if ($dest | path exists) and (not $force) {
        error make {msg: $"($dest) already exists; pass --force to overwrite"}
    }
    let type_flags = (if $input_type == null { [] } else { ["--input-type" $input_type "--output-type" $input_type] })

    let r = (do { ^sops --encrypt --age ($recipient | str join ",") ...$type_flags --output $dest $src } | complete)
    if $r.exit_code != 0 {
        if ($dest | path exists) and ((ls -D $dest | get size | first) == 0b) { rm $dest }
        error make {msg: $"sops failed: ($r.stderr | str trim)"}
    }
    $dest
}

# [nu_lib] Decrypt a sops file with an age identity; returns plaintext, or writes it to --out and returns the path
export def sops-decrypt [
    path: path                  # sops-encrypted file
    --identity (-i): path       # age identity file (passed by path via SOPS_AGE_KEY_FILE)
    --out (-o): path            # write plaintext here instead of returning it
    --input-type: string        # force sops input type
    --force (-f)                # overwrite an existing --out file
]: [ nothing -> any ] {
    require-sops
    if $identity == null { error make {msg: "pass --identity <age key file>"} }
    let src = ($path | path expand)
    if not ($src | path exists) { error make {msg: $"($src) does not exist"} }
    let type_flags = (if $input_type == null { [] } else { ["--input-type" $input_type "--output-type" $input_type] })

    let id = ($identity | path expand)
    if $out == null {
        let r = (with-env {SOPS_AGE_KEY_FILE: $id} { do { ^sops --decrypt ...$type_flags $src } | complete })
        if $r.exit_code != 0 { error make {msg: $"sops failed: ($r.stderr | str trim)"} }
        $r.stdout
    } else {
        let dest = ($out | path expand)
        if ($dest | path exists) and (not $force) {
            error make {msg: $"($dest) already exists; pass --force to overwrite"}
        }
        let r = (with-env {SOPS_AGE_KEY_FILE: $id} { do { ^sops --decrypt ...$type_flags --output $dest $src } | complete })
        if $r.exit_code != 0 {
            if ($dest | path exists) and ((ls -D $dest | get size | first) == 0b) { rm $dest }
            error make {msg: $"sops failed: ($r.stderr | str trim)"}
        }
        $dest
    }
}
