# 1Password-aware wrappers for gh and cargo. Opt-in, load by path:
#
#   use lib/shell/op-plugins.nu *
#
# Deliberately NOT re-exported by lib/shell/mod.nu: these shadow `gh` and `cargo`
# and must never be forced on a machine without 1Password. `^gh` / `^cargo`
# (caret) always bypass them.
#
# gh: GH_TOKEN / GITHUB_TOKEN / GH_AUTH_TOKEN can hold UNRESOLVED `op://...`
# reference strings. gh prefers them over its keyring credential, so every call
# fails with HTTP 401 while `gh auth status` still looks healthy. Unsetting them
# lets gh fall back to the keyring. This is `def --wrapped`, not an alias,
# because aliases are REPL-only and are not expanded in scripts or `nu -c`.
# `op` is not required for gh.

# [nu_lib] gh with token env vars removed so the keyring credential is used
export def --wrapped gh [...args: string] {
    ^env -u GH_TOKEN -u GITHUB_TOKEN -u GH_AUTH_TOKEN gh ...$args
}

# [nu_lib] cargo; only `cargo publish` goes through the 1Password Cargo plugin
export def --wrapped cargo [...args: string] {
    if ($args | first | default "") == "publish" {
        if (which op | is-empty) {
            error make --unspanned {
                msg: "cargo publish needs the 1Password CLI (op) and its Cargo plugin"
                help: "install op, or run `^cargo publish` with a token you provide yourself"
            }
        }
        ^op plugin run -- cargo ...$args
    } else {
        ^cargo ...$args
    }
}
