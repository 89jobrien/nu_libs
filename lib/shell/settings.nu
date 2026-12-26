# Shared $env.config defaults. Deliberately excludes personal choices: colors,
# buffer_editor (pass `--editor` to `shell apply`) and vi/emacs preference
# beyond the emacs default.

# [nu_lib] Record of shared config defaults, merged deeply over $env.config.
export def shell-settings []: [ nothing -> record ] {
    {
        show_banner: false
        edit_mode: emacs
        history: {
            file_format: sqlite
            max_size: 100_000
            sync_on_enter: true
            ignore_space_prefixed: true
        }
        table: { mode: rounded }
        completions: { external: { enable: true } }
        hooks: {
            # expand table columns on wide terminals
            display_output: {||
                if (term size).columns >= 100 { table -e } else { table }
            }
        }
    }
}
