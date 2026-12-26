# nu_libs plugins

`lib/` is split into a portable core and opt-in plugins for external tooling. A Rust
generator, `nuplug`, turns an enable list into a Nushell loader. Nu `use` is parse-time,
so plugins cannot be discovered at runtime; the loader holds literal absolute paths.

## plugin.toml

Every plugin directory holds a `plugin.toml` next to its `mod.nu`.

```toml
name      = "doob"
summary   = "doob todo wrappers"
platforms = ["macos", "linux"]   # optional; omitted = any
entry     = "mod.nu"             # optional; default "mod.nu"
[requires]
bins = ["doob"]
env  = []                        # variable NAMES only, never values
```

- `bins`: executables that must be on PATH. List only binaries the whole plugin needs;
  a plugin with optional tools should under-declare, since an unmet requirement skips it.
- `env`: environment variable names that must be set. Values are never read into output.
  Never put a secret in a manifest.

## nu_libs.toml

Local and untracked, at `<nu config dir>/nu_libs.toml`.

```toml
enable = ["doob", "gkg"]
[external]                       # name = directory containing plugin.toml
magi = "~/dev/magi/nu"
```

Bundled plugins are off by default. `enable` names bundled plugins and external ones.
A leading `~` in an external path is expanded.

## Commands

```nu
plugins sync [--strict]   # resolve, write the loader, report
plugins check [--strict]  # resolve and report; writes nothing
plugins list              # show every discoverable plugin
```

Unmet requirements warn and skip the plugin. With `--strict`, any skipped plugin fails
the command and `sync` writes nothing. The `plugins` commands need the `nuplug` binary:
`taskit install --path crates/nuplug`. There is no Nu fallback, and core never depends
on the binary.

## The loader

`sync` writes `<nu config dir>/autoload/nu_libs-plugins.nu`, one literal absolute
`use "<path>/<entry>" *` line per enabled plugin, sorted by name, written atomically and
only if the content changed. It lives outside the repo.

Because the paths are absolute, **re-run `plugins sync` after moving the checkout.**
`use lib/mod.nu *` provides core only; plugin commands appear after `plugins sync`.
