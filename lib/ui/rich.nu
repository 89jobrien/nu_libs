# [nu_lib] rich — render records as a rich terminal table via the `nu-rich` binary
#
# `nu-rich` is a small Rust crate (tools/nu-rich, built on `rich_rust`). Install it with
# `taskit install --path tools/nu-rich`. Cell strings may use rich markup such as
# `[red]failing[/]`. Without the binary the records are returned unchanged so the
# normal Nu table still renders.

# [nu_lib] Render a table of records with rich styling; falls back to the plain Nu table
export def rich-table [
    --title: string  # table title
] {
    let rows = $in
    if (which nu-rich | is-empty) {
        print -e "rich-table: `nu-rich` not on PATH; showing the plain table (taskit install --path tools/nu-rich)"
        return $rows
    }
    let args = if ($title | is-empty) { [] } else { ['--title' $title] }
    $rows | to json | ^nu-rich ...$args
}

# [nu_lib] Escape text so rich markup does not interpret `[...]` in it (PR titles like "[WIP] x")
export def rich-escape [text: string] {
    $text | str replace --all '[' '\['
}

# [nu_lib] Wrap text in rich markup: `rich-markup red "failing"` gives `[red]failing[/]`
export def rich-markup [style: string, text: string] {
    $"[($style)]($text)[/]"
}
