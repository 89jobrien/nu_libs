# Design: nu_libs core + plugin system (`nuplug`)

**Date:** 2026-12-25
**Status:** Awaiting approval
**Related:** `2026-12-07-nu-libs-shell-centralization-design.md` (separate; `lib/shell/` becomes core, its `apply` API is untouched here)

## Goal

Split `lib/` into a portable core and opt-in plugins for external tooling, with a Rust generator (`nuplug`) that turns an enable list into a parse-time-safe Nushell loader.

## Approved Approach

Core + plugins via a Rust generator, with a thin Nu wrapper and no Nu fallback.

## Context map (verified)

- `lib/mod.nu` currently exports 15 categories. `ai` and `extensions` are already opt-in by direct `use`.
- Core-to-core imports exist (`git/gh-open.nu` -> `ui/rich.nu`, `fs/tree.nu` -> `data/typeof.nu`). **No core file imports a plugin-bound category**, so the split does not break core.
- `rust/mod.nu` exports `workspace.nu` and `rust_ast.nu` (inside `rust`, not the `workspace/` category).
- `git/git-hooks.nu:126` builds a `use` path dynamically (`use ../../($mod).nu`); it must be reviewed during implementation, since a `use` with a computed path is not parse-time-safe.
- `sys/validate-load.nu` loads `lib/mod.nu *`; after the split it validates core only. A plugin load check is added separately (see Testing).
- `tools/nu-rich` already exists with a standalone `[workspace]`; `crates/` does not exist yet.

## Crate ownership

- **Owner:** new crate `nuplug` at `crates/nuplug/`, standalone `[workspace]`, `publish = false`. Single responsibility: resolve enabled plugins against their manifests and emit a loader. It does not belong in `nu-rich` (unrelated) or the root `pi_toolset` package (unrelated).
- **Consumers:** `lib/plugins/mod.nu` (Nu wrapper) shells out to the `nuplug` binary. No Rust crate imports it.
- **Dependencies:** `toml`, `serde` (derive), `serde_json`. No network, no async.

## File layout

```text
crates/nuplug/
  Cargo.toml
  src/main.rs            CLI parsing, wiring
  src/manifest.rs        plugin.toml + nu_libs.toml types
  src/resolve.rs         requirement checks, report
  src/loader.rs          loader rendering + atomic write
lib/plugins/
  mod.nu                 CORE: `plugins sync | check | list`
  <name>/plugin.toml     bundled plugins (moved from lib/<name>/)
  <name>/mod.nu
<nu config dir>/
  nu_libs.toml           LOCAL: enable list + external dirs
  autoload/nu_libs-plugins.nu    GENERATED, never in the repo
```

## Public API

### Manifest and config (TOML)

```toml
# plugin.toml
name      = "doob"
summary   = "doob todo wrappers"
platforms = ["macos", "linux"]   # optional; omitted = any
entry     = "mod.nu"             # optional; default "mod.nu"
[requires]
bins = ["doob"]
env  = []                        # variable NAMES only, never values
```

```toml
# nu_libs.toml (local, untracked)
enable = ["doob", "gkg"]
[external]                       # name = directory containing plugin.toml
magi = "~/dev/magi/nu"
```

### Rust types (signatures only)

```rust
#[derive(Debug, Clone, Deserialize)]
pub struct Manifest {
    pub name: String,
    pub summary: String,
    pub platforms: Option<Vec<String>>,
    pub entry: Option<String>,
    pub requires: Requires,
}

#[derive(Debug, Clone, Default, Deserialize)]
pub struct Requires {
    pub bins: Vec<String>,
    pub env: Vec<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct LocalConfig {
    pub enable: Vec<String>,
    pub external: BTreeMap<String, PathBuf>,
}

#[derive(Debug, Clone, Serialize)]
pub enum PluginStatus {
    Enabled,
    Skipped { reason: SkipReason },
}

#[derive(Debug, Clone, Serialize)]
pub enum SkipReason {
    NotFound,
    PlatformMismatch { host: String },
    MissingBin { name: String },
    MissingEnv { name: String },
    InvalidManifest { detail: String },
}

#[derive(Debug, Clone, Serialize)]
pub struct PluginReport {
    pub name: String,
    pub source: PathBuf,
    pub status: PluginStatus,
}

#[derive(Debug, Clone, Serialize)]
pub struct SyncReport {
    pub plugins: Vec<PluginReport>,
    pub loader_path: PathBuf,
    pub loader_changed: bool,
}
```

### Ports (hexagonal boundary)

```rust
pub trait Host {
    fn os(&self) -> String;
    fn has_bin(&self, name: &str) -> bool;
    fn has_env(&self, name: &str) -> bool;
}

pub trait LoaderSink {
    /// Writes only if content differs; returns whether it wrote.
    fn write_if_changed(&self, path: &Path, content: &str) -> Result<bool, NuplugError>;
}
```

### Functions

```rust
pub fn load_config(path: &Path) -> Result<LocalConfig, NuplugError>;
pub fn discover(repo: &Path, cfg: &LocalConfig) -> Vec<(PathBuf, Result<Manifest, NuplugError>)>;
pub fn resolve(host: &dyn Host, cfg: &LocalConfig, found: Vec<(PathBuf, Result<Manifest, NuplugError>)>) -> Vec<PluginReport>;
pub fn render_loader(enabled: &[(&Manifest, &Path)]) -> String;
pub fn sync(host: &dyn Host, sink: &dyn LoaderSink, repo: &Path, cfg: &LocalConfig, out: &Path) -> Result<SyncReport, NuplugError>;
```

Adapters: `SystemHost` (real PATH/env/OS) and `FsSink` (atomic temp-file + rename). Tests use fakes for both ports.

### CLI

```text
nuplug sync  --config <nu_libs.toml> --repo <root> --out <loader.nu> [--strict]
nuplug check --config <nu_libs.toml> --repo <root> [--strict]
nuplug list  --repo <root> [--config <nu_libs.toml>]
```

All subcommands print a JSON report on stdout. Exit 0 on success. With `--strict`, any skipped plugin exits non-zero. Otherwise skipped plugins are reported and sync still succeeds.

### Nu wrapper (`lib/plugins/mod.nu`, core)

```nu
export def "plugins sync"  [--strict]   # runs nuplug sync, renders report via rich-table
export def "plugins check" [--strict]
export def "plugins list"  []
```

The wrapper passes `--out ($nu.default-config-dir | path join autoload nu_libs-plugins.nu)` and the config at `($nu.default-config-dir | path join nu_libs.toml)`. If `nuplug` is not on PATH it errors with `taskit install --path crates/nuplug`. There is no Nu fallback implementation.

## Data flow

1. **Source:** `nu_libs.toml` (enable list, external dirs) plus `plugin.toml` files under `lib/plugins/*` and external dirs.
2. **Transform:** `resolve` checks each enabled plugin's platform, bins on PATH and env var presence (names only, values never read into output), producing a `PluginReport` per plugin.
3. **Sink:** `render_loader` emits one literal `use <abs path>/<entry> *` per enabled plugin; `FsSink` writes it atomically only if changed; the JSON report goes to stdout and the Nu wrapper renders it.

## Loader properties

- Literal absolute paths, because Nu `use` is parse-time. Moving the checkout means re-running `plugins sync`.
- Written to `autoload/`, so a missing file is not an error on a fresh clone and the repo tree is never dirtied.
- Header comment `# GENERATED by nuplug; do not edit`. Output is deterministic (sorted by plugin name).

## Core and plugin split

- **Core** (exported by `lib/mod.nu`): git, net, fs, data, ui, std, shell, task, sys, plugins.
  - `sys` stays in core but each command guards on `$nu.os-info.name == "macos"` and errors clearly elsewhere.
- **Bundled plugins** (off by default): doob, gkg, hooks, rust, misc, workspace, ai, extensions.
  - `ai` and `extensions` move their runtime needs into `[requires]` (bins/env names).
  - `std/carapace.nu` is macOS-specific and stays in `std` for now; revisit later.

## Integration points and breaking changes

- `lib/mod.nu` stops exporting rust, misc, hooks, workspace, gkg, doob. **Breaking:** `use lib/mod.nu *` no longer provides them until `plugins sync` has run and the autoload file exists.
- The local shell's `nu_libs.nu` autoload keeps working; the user's `nu_libs.toml` enables everything currently loaded, so their shell sees no change.
- `lib/*/` paths for the eight plugins change to `lib/plugins/<name>/`. Hardcoded references in docs, completions and comments must be updated (checked by search before the rename).
- `CLAUDE.md` module structure section and `README.md` need updating.

## Migration order

1. Add `plugin.toml` next to each plugin directory (no moves yet).
2. Add `crates/nuplug` with unit tests using fake `Host` and `LoaderSink`; CI builds and tests it.
3. Add `lib/plugins/mod.nu` wrapper.
4. `git mv lib/<name> lib/plugins/<name>` for the eight plugins. Pure rename, more than 3 files, so this step needs explicit sign-off at plan time.
5. Flip `lib/mod.nu` to core-only.
6. Write the user's `nu_libs.toml`, run `plugins sync`, verify in a real interactive `nu -i -e`.
7. Docs.

## Testing

- **Rust:** unit tests on `resolve` (platform, bin, env, invalid manifest, `--strict`), `render_loader` determinism, `write_if_changed` no-op on identical content. Fakes for both ports.
- **Nu:** `nu --no-config-file -c 'use lib/mod.nu *'` still loads core cleanly; a new validator loads core plus every bundled plugin to catch shadowing (the `kill` class of failure).
- **Interactive:** fresh `nu -i -e` after sync shows the same command set as today for the user's config; repeated `plugins sync` leaves the loader byte-identical.
- No local `cargo` runs; CI builds and tests.

## Out of scope

- The shell-centralization `apply` API and the rest of `lib/shell/`.
- Moving `tools/nu-rich` into `crates/` (follow-up).
- Runtime plugin discovery (impossible with parse-time `use`).
- Plugin versioning, dependencies between plugins, remote fetching.
- Commits, and the existing uncommitted review fixes.
- Fixing the `sys-scan` null-memory crash and remaining hardcoded `/Users/joe` paths (separate work).

## Risk

- [x] Breaking change: yes, `use lib/mod.nu *` loses six categories; directory paths move.
- [x] New external dependency: `toml`, `serde`, `serde_json` (all standard; `serde_json` already used by `nu-rich`). Network: none.
- [ ] Feature flag required: no.
- Open item: `git/git-hooks.nu:126` dynamic `use` path must be reviewed.
- Open item: plugin ordering and name collisions between plugins and core are detected only by the Nu load validator, not by `nuplug`.
