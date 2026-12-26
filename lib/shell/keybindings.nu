# Shared keybindings. Builders return values; `shell apply` merges them into
# $env.config.keybindings by name, so stock bindings (completion_menu,
# history_menu, ...) and local bindings are kept.

# [nu_lib] navi cheatsheet widget (bound to Ctrl+G). No-op when navi is absent.
export def navi_widget [] {
    if (which navi | is-empty) { return }

    let current_input = (commandline)
    let last_command = ($current_input | navi fn widget::last_command | str trim)

    match ($last_command | is-empty) {
        true => { ^navi --print | complete | get stdout }
        false => {
            let find = $"($last_command)_NAVIEND"
            let replacement = (^navi --print --query $last_command | complete | get stdout)
            match ($replacement | str trim | is-empty) {
                false => { $"($current_input)_NAVIEND" | str replace $find $replacement }
                true => $current_input
            }
        }
    }
    | str trim
    | commandline edit --replace $in

    commandline set-cursor --end
}

# [nu_lib] Shared keybinding records. A binding is only returned when the tools
# it calls are on PATH.
export def shell-keybindings []: [ nothing -> list<record> ] {
    let fzf = (which fd | is-not-empty) and (which fzf | is-not-empty)
    let navi = (which navi | is-not-empty)

    [
        (if $fzf {
            {
                name: fzf_file_picker
                modifier: control
                keycode: char_f
                mode: [emacs, vi_insert]
                event: {
                    send: executehostcommand
                    cmd: "commandline edit --insert (fd --type f | fzf | str trim)"
                }
            }
        })
        (if $navi {
            {
                name: navi
                modifier: control
                keycode: char_g
                mode: [emacs vi_normal vi_insert]
                event: { send: executehostcommand cmd: navi_widget }
            }
        })
    ] | compact
}

# [nu_lib] Append `new` bindings to `existing`, skipping any whose name is
# already present (first definition wins, so repeated applies do not duplicate).
export def merge-keybindings [
    existing: list<any>
    new: list<any>
]: [ nothing -> list<any> ] {
    $new | reduce --fold $existing {|kb, acc|
        let name = ($kb.name? | default "")
        if ($name | is-not-empty) and ($name in ($acc | get -o name | compact)) {
            $acc
        } else {
            $acc | append [$kb]
        }
    }
}
