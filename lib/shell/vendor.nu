# Vendor init generation: starship, zoxide, mise, atuin.
#
# Nushell sources $nu.data-dir/vendor/autoload/*.nu at startup, BEFORE the user
# env.nu and config.nu. A script generated during startup therefore takes effect
# on the NEXT shell, not the current one. Generated files are local artifacts and
# are never committed. A missing tool is skipped silently (no error, no file).
#
#   use lib/shell/vendor.nu *
#   vendor-init --dry-run     # report what would be written
#   vendor-init               # write all available tools
#   vendor-init --only [zoxide]

# Tool name -> command that prints its nushell init script.
def vendor-tools []: [ nothing -> list<record<name: string, bin: string, args: list<string>>> ] {
    [
        {name: starship, bin: starship, args: [init nu]}
        {name: zoxide,   bin: zoxide,   args: [init nushell]}
        {name: mise,     bin: mise,     args: [activate nu]}
        {name: atuin,    bin: atuin,    args: [init nu]}
    ]
}

# [nu_lib] Generate tool init scripts into the vendor autoload directory
export def vendor-init [
    --only: list<string>   # restrict to these tools: starship zoxide mise atuin
    --dir: path            # output directory (default: $nu.data-dir/vendor/autoload)
    --dry-run              # report without writing
]: [ nothing -> table ] {
    let known = (vendor-tools | get name)
    let unknown = ($only | default [] | where {|n| $n not-in $known })
    if ($unknown | is-not-empty) {
        error make --unspanned {
            msg: $"unknown vendor tool(s): ($unknown | str join ', ')"
            help: $"valid tools: ($known | str join ', ')"
        }
    }

    let out = ($dir | default ($nu.data-dir | path join "vendor" "autoload"))

    vendor-tools
    | where {|t| $only == null or $t.name in $only }
    | each {|t|
        let dest = ($out | path join $"($t.name).nu")

        if (which $t.bin | is-empty) {
            return {tool: $t.name, status: "missing", path: $dest}
        }
        if $dry_run {
            return {tool: $t.name, status: "would-write", path: $dest}
        }

        let res = (do { run-external $t.bin ...$t.args } | complete)
        if $res.exit_code != 0 or ($res.stdout | str trim | is-empty) {
            # never replace a working file with empty or partial output
            return {tool: $t.name, status: "failed", path: $dest}
        }

        mkdir $out
        let tmp = ($out | path join $".($t.name).(random uuid).tmp")
        $res.stdout | save --force $tmp
        mv --force $tmp $dest
        {tool: $t.name, status: "written", path: $dest}
    }
}
