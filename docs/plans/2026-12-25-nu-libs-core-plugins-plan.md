# Plan: nu_libs core + plugin system (`nuplug`)

**Spec:** `docs/plans/2026-12-25-nu-libs-core-plugins-design.md` (approved 2026-12-25)
**Status:** Not started. Nothing below has been executed.

## Goal

Split `lib/` into a portable core and eight opt-in plugins, with a Rust generator (`nuplug`) that turns an enable list into a parse-time-safe Nushell loader.

## Architecture

- Crates affected: new `crates/nuplug` (standalone `[workspace]`, `publish = false`). No other crate changes.
- Nu files affected: `lib/mod.nu`, new `lib/plugins/mod.nu`, eight directories moved under `lib/plugins/`, docs.
- New types (all in `crates/nuplug/src/`): `Manifest`, `Requires`, `LocalConfig` (`manifest.rs`); `Found`, `PluginStatus`, `SkipReason`, `PluginReport` (`resolve.rs`); `Host`, `SystemHost` (`host.rs`); `LoaderSink`, `FsSink` (`loader.rs`); `SyncReport`, `ListEntry` (`lib.rs`); `Cli`, `Command` (`cli.rs`); `NuplugError` (`error.rs`).
- Data flow: `nu_libs.toml` + `plugin.toml` files -> `discover` -> `resolve` (platform, bins, env) -> `render_loader` -> `FsSink` -> `<nu config dir>/autoload/nu_libs-plugins.nu`; JSON report on stdout -> `plugins` wrapper -> `rich-table`.

## Spec deltas (refinements found while planning; the spec's signatures were provisional)

1. `discover` returns `Vec<Found>` (a struct with `key`, `dir`, `manifest`) instead of a tuple vec, so external config keys and bundled directory names share one lookup key.
2. `load_config` expands a leading `~` in `[external]` paths itself (via a pure `expand_home` helper), so `LocalConfig.external` always holds absolute paths.
3. `PluginReport` serializes flat (`name`, `source`, `state`, `reason`, `note`) with a human `note`, so the Nu wrapper needs no enum handling.
4. Extra public fns `check`, `list`, `has_skips`, and a `cli` module; extra variant `NuplugError::Json`.
5. `--strict` on `sync` checks first and writes nothing if any plugin would be skipped.
6. `tempfile` is a dev-dependency only (tests). Runtime deps stay `toml`, `serde`, `serde_json`.
7. `discover` reads the filesystem directly (not behind a port); tests use a tempdir. Host and loader output stay behind ports.

## Tech stack

- Rust edition 2024, `toml 0.8`, `serde 1` (derive), `serde_json 1`; dev: `tempfile 3`.
- Nushell 0.117 (`path self`, verified in a module with a scratch probe).
- No network, no async.

## Ground rules for execution

- **Never run `cargo` locally.** CI compiles and tests. Rust tasks therefore end with a local commit only; one push happens in Task 10 and CI is read with `gh run view`. Local `taskit check fmt` is allowed.
- Wrap every shell call in `nu -c "..."`. Use the Read/Grep/Glob/Edit tools instead of `cat`/`grep`/`ls`.
- Commit on `develop`, stage explicit paths only, read `git diff --cached --stat` before every commit, never `--no-verify`. Commit trailer: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- The working tree has unrelated in-flight changes (see Task 0). Never stage them.

## Sign-off gates (stop and ask the user at execution time)

| Gate | Task | Why                                                                                                 |
| ---- | ---- | --------------------------------------------------------------------------------------------------- |
| G1   | 0    | Current branch is `main` with a dirty tree; ask before switching to `develop`                       |
| G2   | 1    | Creates 8 new `plugin.toml` files (more than 3 files)                                               |
| G3   | 9    | Adds `.github/workflows/nuplug.yml` (new CI file, written by heredoc)                               |
| G4   | 13   | `git mv` of eight directories (pure rename, hundreds of paths)                                      |
| G5   | 14   | Reference fixes touch more than 3 files                                                             |
| G6   | 15   | `lib/mod.nu` already has uncommitted user edits; commit or park them first                          |
| G7   | 16   | Installing `nuplug` onto PATH and writing the user's `nu_libs.toml` (user must ask for the install) |

## Tasks

### Task 0: Preflight and baseline (gate G1)

**File(s)**: none changed
**Run**: `nu -c "git -C /Users/joe/dev/nu_libs branch --show-current"`

1. `git branch --show-current`. The snapshot says `main`. Ask the user (G1) whether to switch to `develop`; do not `stash` or reset, the tree has unrelated edits.
2. Confirm the in-flight set is unchanged and note it so it is never staged:
   `nu -c "git -C /Users/joe/dev/nu_libs status --short"`. Expected in-flight (not ours): `lib/ai/*`, `lib/data/from-dmidecode.nu`, `lib/net/sockets.nu`, `lib/rust/rust_ast.nu`, `lib/std/nu_defs.nu`, `lib/sys/sys-scan.nu`, `lib/git/mod.nu`, `lib/mod.nu`, `.ctx/HANDOFF.nu_libs.nu_libs.yaml`, `lib/shell/`, `tools/`, the two design docs.
3. Capture the command-set baseline from a real interactive shell:
   `nu -i -e 'help commands | get name | sort | to json | save -f /tmp/nu_libs-cmds-before.json; exit'`
   Verify the file is non-empty (`nu -c "open /tmp/nu_libs-cmds-before.json | length"`). Task 16 diffs against it.
4. Confirm no file named `nu_libs-plugins.nu` already exists:
   `nu -c 'ls ($nu.default-config-dir | path join autoload) | get name'`.

No commit.

### Task 1: Plugin manifests and schema doc (gate G2)

**File(s)**: `lib/{doob,gkg,hooks,rust,misc,workspace,ai,extensions}/plugin.toml` (8 new), `docs/plugins.md` (new)
**Run**: `nu -c "open /Users/joe/dev/nu_libs/lib/doob/plugin.toml | get name"`

1. Derive each plugin's real external commands before writing the manifests. For each directory run
   `Grep` with pattern `\^[a-z][a-z0-9_-]*|which [a-z]` over `lib/<name>/`. `requires.bins` lists commands the module needs at call time, excluding ubiquitous ones (`git`, `curl`, `ssh`). Starting values from the earlier survey, to be corrected by this scan: doob `["doob"]`, gkg `["gkg"]`, hooks `[]`, rust `["taskit"]`, misc `[]`, workspace `[]`, ai `[]`, extensions `[]`. Under-declaring is safe (the plugin still loads); over-declaring would wrongly skip it, so only list a binary the scan proves is required.
2. Create `lib/<name>/plugin.toml` for each, this shape (doob shown; substitute `name`, `summary`, `bins`):
   ```toml
   name    = "doob"
   summary = "doob wrappers for repo-scoped todos, search, notes and handoff sync"

   [requires]
   bins = ["doob"]
   env  = []
   ```
   Summaries (one line each): gkg "gkg code-graph client (needs the local gkg server)"; hooks "git hook helpers"; rust "cargo search, rust AST, coverage, taskit release helpers"; misc "asciinema, zellij, rustic, rbw, website builder"; workspace "multi-repo workspace introspection (proj-index)"; ai "LLM agent primitives (vendored from ai_nu)"; extensions "wrappers for external project repos on disk". Omit `platforms` and `entry` unless the scan shows a need.
3. Write `docs/plugins.md` documenting: the `plugin.toml` fields (`name`, `summary`, `platforms`, `entry`, `[requires] bins/env`, env names only never values), `nu_libs.toml` (`enable`, `[external]`), the three commands, the parse-time/absolute-path rule, and "re-run `plugins sync` after moving the checkout". Content must match the spec's "Manifest and config" section exactly.
4. Verify each manifest parses as TOML: `nu -c "ls /Users/joe/dev/nu_libs/lib/*/plugin.toml | each {|f| open $f.name | get name } | to json"` returns the eight names.
5. Stage the nine paths explicitly, read `git diff --cached --stat`, commit:
   `git commit -m "feat(plugins): add plugin.toml manifests and schema doc" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

### Task 2: Scaffold the `nuplug` crate

**Crate**: `nuplug`
**File(s)**: `crates/nuplug/Cargo.toml`, `crates/nuplug/.gitignore`, `crates/nuplug/src/error.rs`, `crates/nuplug/src/lib.rs` (stub header only here; filled in Task 7)

1. `crates/nuplug/Cargo.toml`:
   ```toml
   [package]
   name = "nuplug"
   version = "0.1.0"
   edition = "2024"
   license = "MIT OR Apache-2.0"
   description = "Resolve nu_libs plugins and generate the Nushell loader"
   publish = false

   [dependencies]
   serde = { version = "1", features = ["derive"] }
   serde_json = "1"
   toml = "0.8"

   [dev-dependencies]
   tempfile = "3"

   [workspace]
   ```
2. `crates/nuplug/.gitignore`: one line `/target`.
3. `crates/nuplug/src/error.rs`:
   ```rust
   use std::fmt;
   use std::path::PathBuf;

   #[derive(Debug)]
   pub enum NuplugError {
       Io { path: PathBuf, source: std::io::Error },
       Toml { path: PathBuf, source: toml::de::Error },
       Json(serde_json::Error),
       Usage(String),
   }

   impl fmt::Display for NuplugError {
       fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
           match self {
               Self::Io { path, source } => write!(f, "{}: {source}", path.display()),
               Self::Toml { path, source } => write!(f, "{}: {source}", path.display()),
               Self::Json(source) => write!(f, "json: {source}"),
               Self::Usage(msg) => write!(f, "{msg}"),
           }
       }
   }

   impl std::error::Error for NuplugError {}
   ```
4. Stage `crates/nuplug/` paths explicitly. Commit: `feat(nuplug): scaffold crate and error type`.

### Task 3: Manifest and config types

**Crate**: `nuplug`
**File(s)**: `crates/nuplug/src/manifest.rs`

1. Tests first (bottom of the file):
   ```rust
   #[cfg(test)]
   mod tests {
       use super::*;

       #[test]
       fn manifest_minimal_defaults() {
           let m = parse_manifest("name = \"a\"\nsummary = \"s\"\n").unwrap();
           assert_eq!(m.name, "a");
           assert!(m.platforms.is_none());
           assert_eq!(m.entry_file(), "mod.nu");
           assert!(m.requires.bins.is_empty() && m.requires.env.is_empty());
       }

       #[test]
       fn manifest_full() {
           let text = "name=\"a\"\nsummary=\"s\"\nplatforms=[\"macos\"]\nentry=\"x.nu\"\n[requires]\nbins=[\"doob\"]\nenv=[\"TOKEN\"]\n";
           let m = parse_manifest(text).unwrap();
           assert_eq!(m.platforms.as_deref(), Some(&["macos".to_string()][..]));
           assert_eq!(m.entry_file(), "x.nu");
           assert_eq!(m.requires.bins, ["doob"]);
           assert_eq!(m.requires.env, ["TOKEN"]);
       }

       #[test]
       fn manifest_missing_name_is_error() {
           assert!(parse_manifest("summary = \"s\"\n").is_err());
       }

       #[test]
       fn expand_home_cases() {
           let home = Some("/h");
           assert_eq!(expand_home(Path::new("~/dev/x"), home), PathBuf::from("/h/dev/x"));
           assert_eq!(expand_home(Path::new("~"), home), PathBuf::from("/h"));
           assert_eq!(expand_home(Path::new("/abs/x"), home), PathBuf::from("/abs/x"));
           assert_eq!(expand_home(Path::new("~/x"), None), PathBuf::from("~/x"));
       }

       #[test]
       fn config_expands_external_and_defaults() {
           let cfg = parse_config("enable=[\"doob\"]\n[external]\nmagi=\"~/dev/magi/nu\"\n", Some("/h")).unwrap();
           assert_eq!(cfg.enable, ["doob"]);
           assert_eq!(cfg.external["magi"], PathBuf::from("/h/dev/magi/nu"));
           assert!(parse_config("", None).unwrap().enable.is_empty());
       }

       #[test]
       fn load_config_missing_file_is_default() {
           let dir = tempfile::tempdir().unwrap();
           let cfg = load_config(&dir.path().join("absent.toml")).unwrap();
           assert!(cfg.enable.is_empty() && cfg.external.is_empty());
       }
   }
   ```
2. Implementation (above the tests):
   ```rust
   use std::collections::BTreeMap;
   use std::path::{Path, PathBuf};

   use serde::Deserialize;

   use crate::error::NuplugError;

   #[derive(Debug, Clone, Deserialize)]
   pub struct Manifest {
       pub name: String,
       pub summary: String,
       #[serde(default)]
       pub platforms: Option<Vec<String>>,
       #[serde(default)]
       pub entry: Option<String>,
       #[serde(default)]
       pub requires: Requires,
   }

   impl Manifest {
       pub fn entry_file(&self) -> &str {
           self.entry.as_deref().unwrap_or("mod.nu")
       }
   }

   #[derive(Debug, Clone, Default, Deserialize)]
   pub struct Requires {
       #[serde(default)]
       pub bins: Vec<String>,
       #[serde(default)]
       pub env: Vec<String>,
   }

   #[derive(Debug, Clone, Default, Deserialize)]
   pub struct LocalConfig {
       #[serde(default)]
       pub enable: Vec<String>,
       #[serde(default)]
       pub external: BTreeMap<String, PathBuf>,
   }

   pub fn expand_home(path: &Path, home: Option<&str>) -> PathBuf {
       let Some(home) = home else {
           return path.to_path_buf();
       };
       if path == Path::new("~") {
           return PathBuf::from(home);
       }
       match path.strip_prefix("~") {
           Ok(rest) => Path::new(home).join(rest),
           Err(_) => path.to_path_buf(),
       }
   }

   pub fn parse_manifest(text: &str) -> Result<Manifest, toml::de::Error> {
       toml::from_str(text)
   }

   pub fn parse_config(text: &str, home: Option<&str>) -> Result<LocalConfig, toml::de::Error> {
       let mut cfg: LocalConfig = toml::from_str(text)?;
       for dir in cfg.external.values_mut() {
           *dir = expand_home(dir, home);
       }
       Ok(cfg)
   }

   pub fn load_config(path: &Path) -> Result<LocalConfig, NuplugError> {
       let text = match std::fs::read_to_string(path) {
           Ok(text) => text,
           Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(LocalConfig::default()),
           Err(source) => {
               return Err(NuplugError::Io { path: path.to_path_buf(), source });
           }
       };
       let home = std::env::var("HOME").ok();
       parse_config(&text, home.as_deref())
           .map_err(|source| NuplugError::Toml { path: path.to_path_buf(), source })
   }

   pub fn read_manifest(dir: &Path) -> Result<Manifest, NuplugError> {
       let path = dir.join("plugin.toml");
       let text = std::fs::read_to_string(&path)
           .map_err(|source| NuplugError::Io { path: path.clone(), source })?;
       parse_manifest(&text).map_err(|source| NuplugError::Toml { path, source })
   }
   ```
3. Run `taskit check fmt` (allowed). Stage `crates/nuplug/src/manifest.rs`. Commit: `feat(nuplug): manifest and local config types`.

### Task 4: Host port and system adapter

**Crate**: `nuplug`
**File(s)**: `crates/nuplug/src/host.rs`

1. Write:
   ```rust
   use std::path::Path;

   pub trait Host {
       fn os(&self) -> String;
       fn has_bin(&self, name: &str) -> bool;
       fn has_env(&self, name: &str) -> bool;
   }

   pub struct SystemHost;

   impl Host for SystemHost {
       fn os(&self) -> String {
           std::env::consts::OS.to_string()
       }

       fn has_bin(&self, name: &str) -> bool {
           let Some(paths) = std::env::var_os("PATH") else {
               return false;
           };
           std::env::split_paths(&paths).any(|dir| is_executable(&dir.join(name)))
       }

       fn has_env(&self, name: &str) -> bool {
           std::env::var_os(name).is_some_and(|v| !v.is_empty())
       }
   }

   #[cfg(unix)]
   fn is_executable(path: &Path) -> bool {
       use std::os::unix::fs::PermissionsExt;
       std::fs::metadata(path)
           .map(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
           .unwrap_or(false)
   }

   #[cfg(not(unix))]
   fn is_executable(path: &Path) -> bool {
       path.is_file()
   }

   #[cfg(test)]
   pub(crate) mod fakes {
       use super::Host;

       pub struct FakeHost {
           pub os: String,
           pub bins: Vec<String>,
           pub env: Vec<String>,
       }

       impl FakeHost {
           pub fn new(os: &str, bins: &[&str], env: &[&str]) -> Self {
               Self {
                   os: os.to_string(),
                   bins: bins.iter().map(|s| s.to_string()).collect(),
                   env: env.iter().map(|s| s.to_string()).collect(),
               }
           }
       }

       impl Host for FakeHost {
           fn os(&self) -> String {
               self.os.clone()
           }
           fn has_bin(&self, name: &str) -> bool {
               self.bins.iter().any(|b| b == name)
           }
           fn has_env(&self, name: &str) -> bool {
               self.env.iter().any(|e| e == name)
           }
       }
   }

   #[cfg(test)]
   mod tests {
       use super::*;

       #[test]
       fn system_host_reports_known_os_and_missing_things() {
           let host = SystemHost;
           assert!(!host.os().is_empty());
           assert!(!host.has_bin("definitely-not-a-real-binary-nuplug"));
           assert!(!host.has_env("NUPLUG_DEFINITELY_UNSET_VAR"));
       }
   }
   ```
2. Stage, commit: `feat(nuplug): Host port and SystemHost adapter`.

### Task 5: Discovery and resolution

**Crate**: `nuplug`
**File(s)**: `crates/nuplug/src/resolve.rs`

1. Implementation:
   ```rust
   use std::collections::{BTreeMap, BTreeSet};
   use std::fmt;
   use std::path::{Path, PathBuf};

   use serde::Serialize;

   use crate::error::NuplugError;
   use crate::host::Host;
   use crate::manifest::{LocalConfig, Manifest, read_manifest};

   #[derive(Debug)]
   pub struct Found {
       pub key: String,
       pub dir: PathBuf,
       pub manifest: Result<Manifest, NuplugError>,
   }

   #[derive(Debug, Clone, PartialEq, Eq, Serialize)]
   #[serde(tag = "state", rename_all = "snake_case")]
   pub enum PluginStatus {
       Enabled,
       Skipped { reason: SkipReason },
   }

   #[derive(Debug, Clone, PartialEq, Eq, Serialize)]
   #[serde(tag = "kind", rename_all = "snake_case")]
   pub enum SkipReason {
       NotFound,
       PlatformMismatch { host: String },
       MissingBin { name: String },
       MissingEnv { name: String },
       InvalidManifest { detail: String },
   }

   impl fmt::Display for SkipReason {
       fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
           match self {
               Self::NotFound => write!(f, "no plugin.toml found for this name"),
               Self::PlatformMismatch { host } => write!(f, "not supported on {host}"),
               Self::MissingBin { name } => write!(f, "`{name}` not on PATH"),
               Self::MissingEnv { name } => write!(f, "env var {name} is unset"),
               Self::InvalidManifest { detail } => write!(f, "invalid manifest: {detail}"),
           }
       }
   }

   #[derive(Debug, Clone, PartialEq, Eq, Serialize)]
   pub struct PluginReport {
       pub name: String,
       pub source: PathBuf,
       #[serde(flatten)]
       pub status: PluginStatus,
       pub note: String,
   }

   pub fn discover(repo: &Path, cfg: &LocalConfig) -> Vec<Found> {
       let mut found: BTreeMap<String, Found> = BTreeMap::new();
       if let Ok(entries) = std::fs::read_dir(repo.join("lib").join("plugins")) {
           for entry in entries.flatten() {
               let dir = entry.path();
               if dir.join("plugin.toml").is_file() {
                   let key = entry.file_name().to_string_lossy().into_owned();
                   found.insert(key.clone(), Found { key, manifest: read_manifest(&dir), dir });
               }
           }
       }
       for (key, dir) in &cfg.external {
           found.insert(
               key.clone(),
               Found { key: key.clone(), manifest: read_manifest(dir), dir: dir.clone() },
           );
       }
       found.into_values().collect()
   }

   pub fn resolve(host: &dyn Host, cfg: &LocalConfig, found: &[Found]) -> Vec<PluginReport> {
       let names: BTreeSet<&String> = cfg.enable.iter().collect();
       names
           .into_iter()
           .map(|name| report_for(host, name, found.iter().find(|f| &f.key == name)))
           .collect()
   }

   pub fn has_skips(reports: &[PluginReport]) -> bool {
       reports.iter().any(|r| matches!(r.status, PluginStatus::Skipped { .. }))
   }

   fn report_for(host: &dyn Host, name: &str, found: Option<&Found>) -> PluginReport {
       let Some(f) = found else {
           return skipped(name, PathBuf::new(), SkipReason::NotFound);
       };
       let manifest = match &f.manifest {
           Ok(m) if m.name == name => m,
           Ok(m) => {
               let detail = format!("manifest name `{}` does not match `{name}`", m.name);
               return skipped(name, f.dir.clone(), SkipReason::InvalidManifest { detail });
           }
           Err(e) => {
               let detail = e.to_string();
               return skipped(name, f.dir.clone(), SkipReason::InvalidManifest { detail });
           }
       };
       match unmet(host, manifest) {
           Some(reason) => skipped(name, f.dir.clone(), reason),
           None => PluginReport {
               name: name.to_string(),
               source: f.dir.clone(),
               status: PluginStatus::Enabled,
               note: String::new(),
           },
       }
   }

   fn unmet(host: &dyn Host, m: &Manifest) -> Option<SkipReason> {
       if let Some(platforms) = &m.platforms {
           let os = host.os();
           if !platforms.is_empty() && !platforms.iter().any(|p| *p == os) {
               return Some(SkipReason::PlatformMismatch { host: os });
           }
       }
       if let Some(bin) = m.requires.bins.iter().find(|b| !host.has_bin(b)) {
           return Some(SkipReason::MissingBin { name: bin.clone() });
       }
       m.requires
           .env
           .iter()
           .find(|e| !host.has_env(e))
           .map(|e| SkipReason::MissingEnv { name: e.clone() })
   }

   fn skipped(name: &str, source: PathBuf, reason: SkipReason) -> PluginReport {
       let note = reason.to_string();
       PluginReport {
           name: name.to_string(),
           source,
           status: PluginStatus::Skipped { reason },
           note,
       }
   }
   ```
2. Tests (bottom of file):
   ```rust
   #[cfg(test)]
   mod tests {
       use super::*;
       use crate::host::fakes::FakeHost;
       use crate::manifest::Requires;

       fn m(name: &str, platforms: Option<&[&str]>, bins: &[&str], env: &[&str]) -> Manifest {
           Manifest {
               name: name.into(),
               summary: "s".into(),
               platforms: platforms.map(|p| p.iter().map(|s| s.to_string()).collect()),
               entry: None,
               requires: Requires {
                   bins: bins.iter().map(|s| s.to_string()).collect(),
                   env: env.iter().map(|s| s.to_string()).collect(),
               },
           }
       }

       fn found(key: &str, manifest: Manifest) -> Found {
           Found { key: key.into(), dir: PathBuf::from(format!("/r/lib/plugins/{key}")), manifest: Ok(manifest) }
       }

       fn cfg(enable: &[&str]) -> LocalConfig {
           LocalConfig { enable: enable.iter().map(|s| s.to_string()).collect(), external: Default::default() }
       }

       fn reason(r: &PluginReport) -> &SkipReason {
           match &r.status {
               PluginStatus::Skipped { reason } => reason,
               PluginStatus::Enabled => panic!("expected skipped"),
           }
       }

       #[test]
       fn enabled_when_requirements_met() {
           let host = FakeHost::new("macos", &["doob"], &["T"]);
           let f = [found("doob", m("doob", Some(&["macos"]), &["doob"], &["T"]))];
           let r = resolve(&host, &cfg(&["doob"]), &f);
           assert_eq!(r[0].status, PluginStatus::Enabled);
           assert!(r[0].note.is_empty());
       }

       #[test]
       fn not_found() {
           let r = resolve(&FakeHost::new("macos", &[], &[]), &cfg(&["ghost"]), &[]);
           assert_eq!(reason(&r[0]), &SkipReason::NotFound);
       }

       #[test]
       fn platform_mismatch() {
           let f = [found("sysx", m("sysx", Some(&["macos"]), &[], &[]))];
           let r = resolve(&FakeHost::new("linux", &[], &[]), &cfg(&["sysx"]), &f);
           assert_eq!(reason(&r[0]), &SkipReason::PlatformMismatch { host: "linux".into() });
       }

       #[test]
       fn missing_bin_then_env() {
           let f = [found("a", m("a", None, &["tool"], &["TOKEN"]))];
           let r = resolve(&FakeHost::new("linux", &[], &[]), &cfg(&["a"]), &f);
           assert_eq!(reason(&r[0]), &SkipReason::MissingBin { name: "tool".into() });
           let r = resolve(&FakeHost::new("linux", &["tool"], &[]), &cfg(&["a"]), &f);
           assert_eq!(reason(&r[0]), &SkipReason::MissingEnv { name: "TOKEN".into() });
       }

       #[test]
       fn invalid_manifest_and_name_mismatch() {
           let bad = Found {
               key: "bad".into(),
               dir: PathBuf::from("/r/bad"),
               manifest: Err(NuplugError::Usage("boom".into())),
           };
           let mismatch = found("x", m("y", None, &[], &[]));
           let r = resolve(&FakeHost::new("linux", &[], &[]), &cfg(&["bad", "x"]), &[bad, mismatch]);
           assert!(matches!(reason(&r[0]), SkipReason::InvalidManifest { detail } if detail.contains("boom")));
           assert!(matches!(reason(&r[1]), SkipReason::InvalidManifest { detail } if detail.contains("does not match")));
       }

       #[test]
       fn enable_list_is_deduped_and_sorted() {
           let f = [found("a", m("a", None, &[], &[])), found("b", m("b", None, &[], &[]))];
           let r = resolve(&FakeHost::new("linux", &[], &[]), &cfg(&["b", "a", "a"]), &f);
           let names: Vec<&str> = r.iter().map(|p| p.name.as_str()).collect();
           assert_eq!(names, ["a", "b"]);
           assert!(!has_skips(&r));
       }

       #[test]
       fn report_serializes_flat() {
           let r = skipped("a", PathBuf::new(), SkipReason::MissingBin { name: "x".into() });
           let v = serde_json::to_value(&r).unwrap();
           assert_eq!(v["state"], "skipped");
           assert_eq!(v["reason"]["kind"], "missing_bin");
           assert_eq!(v["note"], "`x` not on PATH");
       }

       #[test]
       fn discover_scans_bundled_and_external_overrides() {
           let tmp = tempfile::tempdir().unwrap();
           let repo = tmp.path();
           let bundled = repo.join("lib/plugins/doob");
           std::fs::create_dir_all(&bundled).unwrap();
           std::fs::write(bundled.join("plugin.toml"), "name=\"doob\"\nsummary=\"b\"\n").unwrap();
           std::fs::create_dir_all(repo.join("lib/plugins/nomanifest")).unwrap();
           let ext = tmp.path().join("ext");
           std::fs::create_dir_all(&ext).unwrap();
           std::fs::write(ext.join("plugin.toml"), "name=\"doob\"\nsummary=\"external\"\n").unwrap();
           let mut c = cfg(&["doob"]);
           c.external.insert("doob".into(), ext.clone());
           c.external.insert("broken".into(), tmp.path().join("missing"));
           let found = discover(repo, &c);
           let doob = found.iter().find(|f| f.key == "doob").unwrap();
           assert_eq!(doob.dir, ext);
           assert_eq!(doob.manifest.as_ref().unwrap().summary, "external");
           assert!(found.iter().find(|f| f.key == "broken").unwrap().manifest.is_err());
           assert!(found.iter().all(|f| f.key != "nomanifest"));
       }
   }
   ```
3. Stage, commit: `feat(nuplug): discover and resolve plugins against host`.

### Task 6: Loader rendering and atomic sink

**Crate**: `nuplug`
**File(s)**: `crates/nuplug/src/loader.rs`

1. Implementation:
   ```rust
   use std::path::{Path, PathBuf};

   use crate::error::NuplugError;
   use crate::manifest::Manifest;

   pub trait LoaderSink {
       /// Writes only if content differs; returns whether it wrote.
       fn write_if_changed(&self, path: &Path, content: &str) -> Result<bool, NuplugError>;
   }

   pub struct FsSink;

   impl LoaderSink for FsSink {
       fn write_if_changed(&self, path: &Path, content: &str) -> Result<bool, NuplugError> {
           if std::fs::read_to_string(path).is_ok_and(|old| old == content) {
               return Ok(false);
           }
           let io = |source: std::io::Error| NuplugError::Io { path: path.to_path_buf(), source };
           if let Some(parent) = path.parent() {
               std::fs::create_dir_all(parent).map_err(io)?;
           }
           let mut tmp = path.as_os_str().to_owned();
           tmp.push(".tmp");
           let tmp = PathBuf::from(tmp);
           std::fs::write(&tmp, content).map_err(io)?;
           std::fs::rename(&tmp, path).map_err(io)?;
           Ok(true)
       }
   }

   pub fn render_loader(enabled: &[(&Manifest, &Path)]) -> String {
       let mut rows: Vec<(&str, PathBuf)> = enabled
           .iter()
           .map(|(m, dir)| (m.name.as_str(), dir.join(m.entry_file())))
           .collect();
       rows.sort_by(|a, b| a.0.cmp(b.0));
       let mut out = String::from(
           "# GENERATED by nuplug; do not edit.\n# Re-run `plugins sync` after moving the nu_libs checkout.\n",
       );
       for (_, entry) in rows {
           out.push_str(&format!("use {} *\n", nu_quote(&entry.to_string_lossy())));
       }
       out
   }

   fn nu_quote(s: &str) -> String {
       format!("\"{}\"", s.replace('\\', "\\\\").replace('"', "\\\""))
   }

   #[cfg(test)]
   pub(crate) mod fakes {
       use super::*;
       use std::cell::RefCell;

       #[derive(Default)]
       pub struct FakeSink {
           pub writes: RefCell<Vec<(PathBuf, String)>>,
           pub changed: bool,
       }

       impl LoaderSink for FakeSink {
           fn write_if_changed(&self, path: &Path, content: &str) -> Result<bool, NuplugError> {
               self.writes.borrow_mut().push((path.to_path_buf(), content.to_string()));
               Ok(self.changed)
           }
       }
   }

   #[cfg(test)]
   mod tests {
       use super::*;
       use crate::manifest::{Manifest, Requires};

       fn man(name: &str, entry: Option<&str>) -> Manifest {
           Manifest {
               name: name.into(),
               summary: "s".into(),
               platforms: None,
               entry: entry.map(String::from),
               requires: Requires::default(),
           }
       }

       #[test]
       fn render_is_sorted_quoted_and_deterministic() {
           let (b, a) = (man("b", None), man("a", Some("x.nu")));
           let pb = Path::new("/r/lib/plugins/b");
           let pa = Path::new("/My Dir/a");
           let first = render_loader(&[(&b, pb), (&a, pa)]);
           let second = render_loader(&[(&a, pa), (&b, pb)]);
           assert_eq!(first, second);
           let lines: Vec<&str> = first.lines().collect();
           assert_eq!(lines[2], "use \"/My Dir/a/x.nu\" *");
           assert_eq!(lines[3], "use \"/r/lib/plugins/b/mod.nu\" *");
       }

       #[test]
       fn render_empty_has_only_header() {
           assert_eq!(render_loader(&[]).lines().count(), 2);
       }

       #[test]
       fn quote_escapes_backslash_and_quote() {
           assert_eq!(nu_quote("a\"b\\c"), "\"a\\\"b\\\\c\"");
       }

       #[test]
       fn fs_sink_writes_then_noops_then_rewrites() {
           let tmp = tempfile::tempdir().unwrap();
           let path = tmp.path().join("autoload/nu_libs-plugins.nu");
           assert!(FsSink.write_if_changed(&path, "one\n").unwrap());
           assert!(!FsSink.write_if_changed(&path, "one\n").unwrap());
           assert!(FsSink.write_if_changed(&path, "two\n").unwrap());
           assert_eq!(std::fs::read_to_string(&path).unwrap(), "two\n");
           assert!(!tmp.path().join("autoload/nu_libs-plugins.nu.tmp").exists());
       }
   }
   ```
2. Stage, commit: `feat(nuplug): loader rendering and atomic filesystem sink`.

### Task 7: Orchestration (`sync`, `check`, `list`)

**Crate**: `nuplug`
**File(s)**: `crates/nuplug/src/lib.rs`

1. Write `lib.rs`:
   ```rust
   //! nuplug: resolve nu_libs plugins and generate the Nushell loader.

   pub mod cli;
   pub mod error;
   pub mod host;
   pub mod loader;
   pub mod manifest;
   pub mod resolve;

   use std::path::{Path, PathBuf};

   use serde::Serialize;

   pub use error::NuplugError;
   pub use host::{Host, SystemHost};
   pub use loader::{FsSink, LoaderSink, render_loader};
   pub use manifest::{LocalConfig, Manifest, Requires, load_config};
   pub use resolve::{Found, PluginReport, PluginStatus, SkipReason, discover, has_skips, resolve};

   #[derive(Debug, Clone, Serialize)]
   pub struct SyncReport {
       pub plugins: Vec<PluginReport>,
       pub loader_path: PathBuf,
       pub loader_changed: bool,
   }

   #[derive(Debug, Clone, Serialize)]
   pub struct ListEntry {
       pub name: String,
       pub summary: String,
       pub enabled: bool,
       pub source: PathBuf,
   }

   pub fn check(host: &dyn Host, repo: &Path, cfg: &LocalConfig) -> Vec<PluginReport> {
       resolve(host, cfg, &discover(repo, cfg))
   }

   pub fn sync(
       host: &dyn Host,
       sink: &dyn LoaderSink,
       repo: &Path,
       cfg: &LocalConfig,
       out: &Path,
   ) -> Result<SyncReport, NuplugError> {
       let found = discover(repo, cfg);
       let plugins = resolve(host, cfg, &found);
       let enabled: Vec<(&Manifest, &Path)> = plugins
           .iter()
           .filter(|r| r.status == PluginStatus::Enabled)
           .filter_map(|r| found.iter().find(|f| f.key == r.name))
           .filter_map(|f| f.manifest.as_ref().ok().map(|m| (m, f.dir.as_path())))
           .collect();
       let loader_changed = sink.write_if_changed(out, &render_loader(&enabled))?;
       Ok(SyncReport { plugins, loader_path: out.to_path_buf(), loader_changed })
   }

   pub fn list(repo: &Path, cfg: &LocalConfig) -> Vec<ListEntry> {
       discover(repo, cfg)
           .into_iter()
           .map(|f| ListEntry {
               enabled: cfg.enable.contains(&f.key),
               summary: match &f.manifest {
                   Ok(m) => m.summary.clone(),
                   Err(e) => format!("invalid manifest: {e}"),
               },
               name: f.key,
               source: f.dir,
           })
           .collect()
   }

   #[cfg(test)]
   mod tests {
       use super::*;
       use crate::host::fakes::FakeHost;
       use crate::loader::fakes::FakeSink;

       fn repo_with(plugins: &[(&str, &str)]) -> tempfile::TempDir {
           let tmp = tempfile::tempdir().unwrap();
           for (name, bins) in plugins {
               let dir = tmp.path().join("lib/plugins").join(name);
               std::fs::create_dir_all(&dir).unwrap();
               std::fs::write(
                   dir.join("plugin.toml"),
                   format!("name=\"{name}\"\nsummary=\"{name} s\"\n[requires]\nbins=[{bins}]\n"),
               )
               .unwrap();
           }
           tmp
       }

       fn cfg(enable: &[&str]) -> LocalConfig {
           LocalConfig { enable: enable.iter().map(|s| s.to_string()).collect(), external: Default::default() }
       }

       #[test]
       fn sync_emits_only_satisfied_plugins() {
           let tmp = repo_with(&[("doob", "\"doob\""), ("gkg", "\"gkg\"")]);
           let host = FakeHost::new("macos", &["doob"], &[]);
           let sink = FakeSink::default();
           let out = Path::new("/cfg/autoload/nu_libs-plugins.nu");
           let report = sync(&host, &sink, tmp.path(), &cfg(&["doob", "gkg", "ghost"]), out).unwrap();
           assert_eq!(report.plugins.len(), 3);
           assert!(has_skips(&report.plugins));
           let writes = sink.writes.borrow();
           assert_eq!(writes.len(), 1);
           assert!(writes[0].1.contains("lib/plugins/doob/mod.nu"));
           assert!(!writes[0].1.contains("gkg"));
       }

       #[test]
       fn check_never_writes_and_list_marks_enabled() {
           let tmp = repo_with(&[("doob", ""), ("gkg", "")]);
           let reports = check(&FakeHost::new("linux", &[], &[]), tmp.path(), &cfg(&["doob"]));
           assert!(!has_skips(&reports));
           let entries = list(tmp.path(), &cfg(&["doob"]));
           assert_eq!(entries.len(), 2);
           assert!(entries.iter().find(|e| e.name == "doob").unwrap().enabled);
           assert!(!entries.iter().find(|e| e.name == "gkg").unwrap().enabled);
       }
   }
   ```
2. Stage, commit: `feat(nuplug): sync, check and list orchestration`.

### Task 8: CLI parsing and binary

**Crate**: `nuplug`
**File(s)**: `crates/nuplug/src/cli.rs`, `crates/nuplug/src/main.rs`

1. `cli.rs`:
   ```rust
   use std::path::PathBuf;

   use crate::error::NuplugError;

   pub const USAGE: &str = "usage: nuplug <sync|check|list> --repo <dir> [--config <nu_libs.toml>] [--out <loader.nu>] [--strict]";

   #[derive(Debug, Clone, Copy, PartialEq, Eq)]
   pub enum Command {
       Sync,
       Check,
       List,
   }

   #[derive(Debug, Clone)]
   pub struct Cli {
       pub command: Command,
       pub config: Option<PathBuf>,
       pub repo: Option<PathBuf>,
       pub out: Option<PathBuf>,
       pub strict: bool,
   }

   pub fn parse_args(args: &[String]) -> Result<Cli, NuplugError> {
       let mut iter = args.iter();
       let command = match iter.next().map(String::as_str) {
           Some("sync") => Command::Sync,
           Some("check") => Command::Check,
           Some("list") => Command::List,
           Some(other) => return Err(NuplugError::Usage(format!("unknown subcommand `{other}`\n{USAGE}"))),
           None => return Err(NuplugError::Usage(USAGE.to_string())),
       };
       let mut cli = Cli { command, config: None, repo: None, out: None, strict: false };
       while let Some(flag) = iter.next() {
           match flag.as_str() {
               "--strict" => cli.strict = true,
               "--config" => cli.config = Some(value(&mut iter, flag)?),
               "--repo" => cli.repo = Some(value(&mut iter, flag)?),
               "--out" => cli.out = Some(value(&mut iter, flag)?),
               other => return Err(NuplugError::Usage(format!("unknown flag `{other}`\n{USAGE}"))),
           }
       }
       Ok(cli)
   }

   fn value(iter: &mut std::slice::Iter<'_, String>, flag: &str) -> Result<PathBuf, NuplugError> {
       iter.next()
           .map(PathBuf::from)
           .ok_or_else(|| NuplugError::Usage(format!("{flag} needs a value")))
   }

   #[cfg(test)]
   mod tests {
       use super::*;

       fn args(a: &[&str]) -> Vec<String> {
           a.iter().map(|s| s.to_string()).collect()
       }

       #[test]
       fn parses_sync_with_all_flags() {
           let cli = parse_args(&args(&["sync", "--config", "c.toml", "--repo", "/r", "--out", "/o.nu", "--strict"])).unwrap();
           assert_eq!(cli.command, Command::Sync);
           assert_eq!(cli.config, Some(PathBuf::from("c.toml")));
           assert_eq!(cli.repo, Some(PathBuf::from("/r")));
           assert_eq!(cli.out, Some(PathBuf::from("/o.nu")));
           assert!(cli.strict);
       }

       #[test]
       fn rejects_bad_input() {
           assert!(parse_args(&args(&[])).is_err());
           assert!(parse_args(&args(&["frob"])).is_err());
           assert!(parse_args(&args(&["list", "--wat"])).is_err());
           assert!(parse_args(&args(&["list", "--repo"])).is_err());
       }
   }
   ```
2. `main.rs`:
   ```rust
   use std::process::ExitCode;

   use nuplug::cli::{Command, parse_args};
   use nuplug::{
       FsSink, LocalConfig, NuplugError, SyncReport, SystemHost, check, has_skips, list, load_config, sync,
   };
   use serde::Serialize;

   fn main() -> ExitCode {
       let args: Vec<String> = std::env::args().skip(1).collect();
       match run(&args) {
           Ok(code) => code,
           Err(e) => {
               eprintln!("nuplug: {e}");
               ExitCode::from(2)
           }
       }
   }

   fn print_json<T: Serialize>(value: &T) -> Result<(), NuplugError> {
       println!("{}", serde_json::to_string(value).map_err(NuplugError::Json)?);
       Ok(())
   }

   fn run(args: &[String]) -> Result<ExitCode, NuplugError> {
       let cli = parse_args(args)?;
       let repo = cli
           .repo
           .clone()
           .ok_or_else(|| NuplugError::Usage("--repo is required".into()))?;
       let cfg = match &cli.config {
           Some(path) => load_config(path)?,
           None => LocalConfig::default(),
       };
       let host = SystemHost;
       match cli.command {
           Command::List => {
               print_json(&list(&repo, &cfg))?;
               Ok(ExitCode::SUCCESS)
           }
           Command::Check => {
               let reports = check(&host, &repo, &cfg);
               print_json(&reports)?;
               Ok(if cli.strict && has_skips(&reports) { ExitCode::FAILURE } else { ExitCode::SUCCESS })
           }
           Command::Sync => {
               let out = cli
                   .out
                   .clone()
                   .ok_or_else(|| NuplugError::Usage("--out is required for sync".into()))?;
               if cli.strict {
                   let plugins = check(&host, &repo, &cfg);
                   if has_skips(&plugins) {
                       print_json(&SyncReport { plugins, loader_path: out, loader_changed: false })?;
                       return Ok(ExitCode::FAILURE);
                   }
               }
               print_json(&sync(&host, &FsSink, &repo, &cfg, &out)?)?;
               Ok(ExitCode::SUCCESS)
           }
       }
   }
   ```
3. Run `taskit check fmt`. Stage `crates/nuplug/src/cli.rs` and `main.rs`. Commit: `feat(nuplug): CLI parsing and binary entry point`.

### Task 9: CI workflow for the crate (gate G3)

**File(s)**: `.github/workflows/nuplug.yml` (new)

The Write tool is blocked for workflow files; use a Bash heredoc. Pattern reference: `~/dev/minibox` ci.yml (adopt its toolchain pin and nextest usage if preferred; `cargo test` is used here to keep the file minimal).

1. Create the file with:
   ```yaml
   name: nuplug

   on:
     push:
       paths: ["crates/nuplug/**", ".github/workflows/nuplug.yml"]
     pull_request:
       paths: ["crates/nuplug/**", ".github/workflows/nuplug.yml"]

   jobs:
     test:
       runs-on: ubuntu-latest
       defaults:
         run:
           working-directory: crates/nuplug
       steps:
         - uses: actions/checkout@v4
         - uses: dtolnay/rust-toolchain@stable
           with:
             components: rustfmt, clippy
         - uses: Swatinem/rust-cache@v2
           with:
             workspaces: crates/nuplug
         - run: cargo fmt --check
         - run: cargo clippy --all-targets -- -D warnings
         - run: cargo test
   ```
2. Verify it parses: `nu -c "open /Users/joe/dev/nu_libs/.github/workflows/nuplug.yml | get jobs.test.runs-on"` (expect `ubuntu-latest`; dotted cell path may need `get jobs | get test | get runs-on`).
3. Stage the one path. Commit: `ci(nuplug): fmt, clippy and test the nuplug crate`.

### Task 10: Push and read CI (gate: user approval to push)

**Run**: `nu -c "gh run list --workflow nuplug.yml --limit 3"`

1. Ask the user to confirm the push of `develop`. Then `git push`.
2. `gh run list --workflow nuplug.yml --limit 3`, then `gh run view <id> --log-failed` on any failure.
3. Fix failures (compile errors, clippy warnings, test failures) in small follow-up commits and re-push until green. Expect first-run issues: this crate has never been compiled. Do not proceed to Task 13 until green.
4. Lockfile: CI generates `Cargo.lock`; do not commit one unless the user asks.

### Task 11: Nu wrapper `plugins sync | check | list`

**File(s)**: `lib/plugins/mod.nu` (new)
**Run**: `nu --no-config-file -c 'use /Users/joe/dev/nu_libs/lib/plugins/mod.nu *; plugins list'`

1. Write `lib/plugins/mod.nu`:
   ```nu
   # [nu_lib] plugins — manage opt-in nu_libs plugins via the `nuplug` generator
   #
   # `plugins sync` writes <nu config dir>/autoload/nu_libs-plugins.nu, which `use`s each
   # enabled plugin by absolute path (Nu `use` is parse-time, so there is no runtime discovery).
   # Enable plugins in <nu config dir>/nu_libs.toml. Re-run `plugins sync` after moving the checkout.
   # Core never depends on the `nuplug` binary: it is only needed when these commands run.

   use ../ui/rich.nu [rich-table]

   const PLUGINS_DIR = (path self .)

   def nuplug-require [] {
       if (which nuplug | is-empty) {
           error make {
               msg: "`nuplug` is not on PATH"
               help: "install it with: taskit install --path crates/nuplug"
           }
       }
   }

   def nuplug-repo [] { $PLUGINS_DIR | path dirname | path dirname }
   def nuplug-config [] { $nu.default-config-dir | path join "nu_libs.toml" }
   def nuplug-loader [] { $nu.default-config-dir | path join "autoload" "nu_libs-plugins.nu" }

   def nuplug-call [args: list<string>] {
       nuplug-require
       let r = (^nuplug ...$args | complete)
       let body = ($r.stdout | str trim)
       if ($body | is-empty) {
           error make {msg: $"nuplug failed: ($r.stderr | str trim)"}
       }
       {report: ($body | from json), code: $r.exit_code}
   }

   def plugins-render [rows: list] {
       $rows
       | each {|r| {name: $r.name, state: $r.state, note: $r.note, source: $r.source} }
       | rich-table --title "plugins"
       | print
   }

   # [nu_lib] Write the plugin loader for the plugins enabled in nu_libs.toml
   export def "plugins sync" [
       --strict  # fail (and write nothing) if any enabled plugin is skipped
   ] {
       let args = (
           ['sync' '--config' (nuplug-config) '--repo' (nuplug-repo) '--out' (nuplug-loader)]
           | append (if $strict { ['--strict'] } else { [] })
       )
       let r = (nuplug-call $args)
       plugins-render $r.report.plugins
       if $r.code != 0 {
           error make {msg: "plugins sync --strict: some plugins were skipped; loader not written"}
       }
       let state = (if $r.report.loader_changed { "updated" } else { "unchanged" })
       print $"loader ($state): ($r.report.loader_path) (open a new shell to pick it up)"
   }

   # [nu_lib] Check enabled plugins against this host without writing anything
   export def "plugins check" [
       --strict  # exit non-zero if any enabled plugin would be skipped
   ] {
       let args = (
           ['check' '--config' (nuplug-config) '--repo' (nuplug-repo)]
           | append (if $strict { ['--strict'] } else { [] })
       )
       let r = (nuplug-call $args)
       plugins-render $r.report
       if $r.code != 0 {
           error make {msg: "plugins check --strict: some plugins would be skipped"}
       }
   }

   # [nu_lib] List bundled and external plugins and whether each is enabled
   export def "plugins list" [] {
       let r = (nuplug-call ['list' '--config' (nuplug-config) '--repo' (nuplug-repo)])
       $r.report | rich-table --title "available plugins" | print
   }
   ```
2. Verify (nu rule: test syntax before relying on it):
   - `nu --no-config-file -c 'use /Users/joe/dev/nu_libs/lib/plugins/mod.nu *; plugins list'` with `nuplug` absent: expect the `nuplug is not on PATH` error with the install hint (proves the missing-binary path and that nothing else breaks).
   - `nu --no-config-file -c 'use /Users/joe/dev/nu_libs/lib/plugins/mod.nu *; help commands | where name =~ "^plugins" | get name'` lists the three commands.
3. Stage `lib/plugins/mod.nu`. Commit: `feat(plugins): nu wrapper for plugins sync, check and list`.

### Task 12: Load validator

**File(s)**: `lib/plugins/validate-load.nu` (new)
**Run**: `nu --no-config-file /Users/joe/dev/nu_libs/lib/plugins/validate-load.nu`

1. Write (a standalone script; not `use`d; mirrors `lib/sys/validate-load.nu`'s purpose, catching shadowing such as the `kill` class):
   ```nu
   #!/usr/bin/env nu
   # Verify core loads alone, and that every bundled plugin loads on top of core.
   # Each target is loaded in a fresh `nu --no-config-file` so a parse failure in one
   # cannot hide another. Run by file path: nu --no-config-file lib/plugins/validate-load.nu

   const HERE = (path self .)

   def load-check [label: string, code: string] {
       let r = (^$nu.current-exe --no-config-file -c $code | complete)
       {target: $label, ok: ($r.exit_code == 0), error: ($r.stderr | str trim)}
   }

   def main [] {
       let repo = ($HERE | path dirname | path dirname)
       let core = (load-check "core" $"use \"($repo)/lib/mod.nu\" *")
       let plugins = (
           ls ($repo | path join lib plugins)
           | where type == dir
           | get name
           | each {|d|
               load-check ($d | path basename) $"use \"($repo)/lib/mod.nu\" *; use \"($d)/mod.nu\" *"
           }
       )
       let rows = ([$core] | append $plugins)
       print ($rows | select target ok error)
       if ($rows | any {|r| not $r.ok }) {
           error make {msg: "plugin load validation failed"}
       }
   }
   ```
2. Do not run it yet (before Task 13 there are no plugin dirs and `lib/mod.nu` still exports everything). It is exercised in Task 15.
3. Stage, commit: `test(plugins): validator that loads core and each bundled plugin`.

### Task 13: Move the eight plugin directories (gate G4)

**File(s)**: `lib/{doob,gkg,hooks,rust,misc,workspace,ai,extensions}` -> `lib/plugins/<name>`

Warning: new shells opened between this task and Task 16 will not see plugin commands (the old `lib/mod.nu` paths break). Run Tasks 13 to 16 in one sitting. Already-open shells are unaffected.

1. Explicit user sign-off (G4), noting these dirs include user-modified files (`lib/ai/*`, `lib/rust/rust_ast.nu`, `lib/rust/taskit-release.nu`); `git mv` keeps working-tree edits at the new path, unstaged.
2. For each name: `nu -c "git -C /Users/joe/dev/nu_libs mv lib/<name> lib/plugins/<name>"` (eight separate calls so one failure is visible).
3. Verify: `nu -c "ls /Users/joe/dev/nu_libs/lib/plugins | get name | path basename | sort"` returns `ai doob extensions gkg hooks mod.nu misc rust validate-load.nu workspace`.
4. Do not commit yet; Task 14 and 15 complete the same logical change. Commit once after Task 15 verifies.

### Task 14: Fix references (gate G5)

**File(s)**: determined by search; expected: files inside moved dirs that `use ../x`, `lib/git/git-hooks.nu`, `lib/sys/validate-load.nu`, `lib/ai/mod.nu` comments, `lib/mod.nu` comments, docs
**Run**: `Grep` (not shell grep)

1. Search for stale paths. Patterns, over `/Users/joe/dev/nu_libs` excluding `.git` and `target`:
   - `lib/(doob|gkg|hooks|rust|misc|workspace|ai|extensions)` (absolute or relative path strings)
   - `use \.\./` inside `lib/plugins/*/` (relative imports now one level deeper: `../data/x.nu` becomes `../../data/x.nu`)
   - `\./(doob|gkg|hooks|rust|misc|workspace)/mod\.nu` (in `lib/mod.nu`; handled in Task 15)
2. Review `lib/git/git-hooks.nu:126` (`use ../../($mod).nu`): a computed `use` path is not parse-time-safe in general; confirm which `$mod` values it takes and that none point into moved directories. Fix only if it does.
3. Present the hit list to the user (G5), then Edit each. Pure path updates only; no behavior changes.
4. Re-run the three searches; expect zero stale hits outside historical docs under `docs/plans/` and `.ctx/` (leave those untouched).

### Task 15: Flip `lib/mod.nu` to core-only (gate G6)

**File(s)**: `lib/mod.nu`
**Run**: `nu --no-config-file /Users/joe/dev/nu_libs/lib/plugins/validate-load.nu`

1. G6: `lib/mod.nu` is already modified by the user. Ask them to commit or park those edits first, or confirm the current content (as of planning, the file is the 28-line version listing git, net, fs, data, ui, std, shell, task, rust, misc, hooks, sys, workspace, gkg, doob). If it differs, merge their additions into the core list below rather than overwriting.
2. Replace the file with:
   ```nu
   # nu_libs — top-level module (core only)
   # Usage:
   #   use lib/mod.nu *          # load core categories into current scope
   #   use lib/git *             # load one category
   #   use lib/git/git_gone.nu * # load one file
   #
   # Plugins (doob, gkg, hooks, rust, misc, workspace, ai, extensions) are opt-in:
   # enable them in <nu config dir>/nu_libs.toml, then run `plugins sync`.
   # See docs/plugins.md.

   export use ./git/mod.nu *
   export use ./net/mod.nu *
   export use ./fs/mod.nu *
   export use ./data/mod.nu *
   export use ./ui/mod.nu *
   export use ./std/mod.nu *
   export use ./shell/mod.nu *
   export use ./task/mod.nu *
   export use ./sys/mod.nu *
   export use ./plugins/mod.nu *
   ```
3. `sys` runtime gate: in each exported `sys` command's entry point (`lib/sys/sys-scan.nu`, `sys-triage.nu`, `sys-reap.nu`, `sys-disk.nu`, `sys-audit.nu`), add as the first statement:
   ```nu
   if $nu.os-info.name != "macos" { error make {msg: "sys-* commands are macOS only"} }
   ```
   `sys-scan.nu` has user edits in flight: add the guard without touching their changes and do not stage that file's other hunks. If that is impractical, ask the user to commit their `sys-scan.nu` edits first.
4. Verify:
   - `nu --no-config-file -c 'use /Users/joe/dev/nu_libs/lib/mod.nu *; help commands | where name =~ "^plugins" | length'` is 3.
   - `nu --no-config-file /Users/joe/dev/nu_libs/lib/plugins/validate-load.nu` shows `core` ok. Each plugin row must be ok, except where a plugin legitimately needs runtime dependencies at parse time (`ai`, `extensions` per `CLAUDE.md`); report any such failure to the user rather than hiding it, and decide then whether it is a plugin bug or a manifest requirement.
   - `nu --no-config-file lib/sys/validate-load.nu` still passes (it loads `lib/mod.nu *`, now core only).
5. Stage explicit paths for the whole move (Tasks 13 to 15): the renamed trees, edited reference files, `lib/mod.nu`, `lib/sys/*.nu` guards. Read `git diff --cached --stat`; confirm no in-flight unrelated file is staged. Commit: `refactor(lib): move external-tooling modules to lib/plugins and make lib/mod.nu core-only` with the trailer.

### Task 16: Install `nuplug`, write the user config, sync, verify (gate G7)

**Run**: `nu -c "nuplug list --repo /Users/joe/dev/nu_libs"`

1. Only if the user asked for the install: `taskit install --path crates/nuplug --dry-run`, then without `--dry-run`. If taskit cannot resolve a workspace from the repo root, run it from `crates/nuplug` (its own workspace). Verify `which nuplug`.
2. Write `<nu config dir>/nu_libs.toml` (resolve the dir with `nu -c 'print $nu.default-config-dir'`; it contains a space, so quote the path). No secrets. Content enables everything the shell loaded before:
   ```toml
   enable = ["doob", "gkg", "hooks", "rust", "misc", "workspace", "ai", "extensions"]
   ```
   If the user did not load `ai`/`extensions` before (they were opt-in), drop those two so the shell stays identical.
3. `nu -c 'use /Users/joe/dev/nu_libs/lib/mod.nu *; plugins check'`; review skips. A skip here means the host lacks a declared binary: fix the manifest or ask the user, do not silence it.
4. `plugins sync`, then run it again and confirm `loader unchanged` (idempotent, byte-identical).
5. Compare against the baseline from Task 0:
   `nu -i -e 'help commands | get name | sort | to json | save -f /tmp/nu_libs-cmds-after.json; exit'`, then
   `nu -c 'let b = (open /tmp/nu_libs-cmds-before.json); let a = (open /tmp/nu_libs-cmds-after.json); {missing: ($b | where {|c| $c not-in $a}), added: ($a | where {|c| $c not-in $b})} | to json'`.
   Expected: `missing` empty; `added` is exactly `plugins sync`, `plugins check`, `plugins list`. Any other `missing` entry is a regression to fix before finishing.
6. No commit (config lives outside the repo).

### Task 17: Docs

**File(s)**: `CLAUDE.md`, `docs/plugins.md` (already created in Task 1; refine), `README.md` only if it lists lib categories (check with Grep first)

1. `CLAUDE.md`: in "Module Structure", mark the eight plugin categories as plugins under `lib/plugins/`, add a "Plugins" subsection (manifest, `nu_libs.toml`, `plugins sync`, parse-time rule, `nuplug` install via `taskit install --path crates/nuplug`), update the `lib/mod.nu` description to core-only, and update the load-validation commands (`lib/plugins/validate-load.nu`).
2. `CLAUDE.md` still contains the earlier line that `ai` and `extensions` are opt-in by direct `use`; replace with the plugin mechanism.
3. Stage the explicit paths. Commit: `docs: document the core/plugin split and nuplug`.

### Task 18: Final verification (VERIFY phase)

**Run**: the commands below

1. `nu -c "gh run list --workflow nuplug.yml --limit 1"` is green on the final commit.
2. `nu --no-config-file /Users/joe/dev/nu_libs/lib/plugins/validate-load.nu` and `nu --no-config-file /Users/joe/dev/nu_libs/lib/sys/validate-load.nu` pass.
3. `git -C /Users/joe/dev/nu_libs status --short`: only the pre-existing in-flight files remain modified; none were staged or committed by this work.
4. Report to the user: what passed, the `ai`/`extensions` load outcome, and the breaking change (`use lib/mod.nu *` no longer provides plugin categories until `plugins sync`).

## Requirement traceability

| Spec requirement                                                    | Task     |
| ------------------------------------------------------------------- | -------- |
| `plugin.toml` per plugin, schema doc                                | 1        |
| `nuplug` crate, ports, adapters, report types                       | 2 to 8   |
| `--strict` semantics, atomic write-if-changed, deterministic loader | 6, 7, 8  |
| CI builds and tests the crate                                       | 9, 10    |
| Nu wrapper, install hint, no Nu fallback                            | 11       |
| Load validator catching shadowing                                   | 12       |
| Bundled plugins under `lib/plugins/`, pure rename                   | 13       |
| Reference fixes, `git-hooks.nu:126` review                          | 14       |
| Core-only `lib/mod.nu`, `sys` macOS gate                            | 15       |
| User `nu_libs.toml`, loader in autoload, no visible change          | 16       |
| `CLAUDE.md` and docs                                                | 17       |
| Verification of no regression                                       | 16.5, 18 |

## Risk

- [x] Breaking change: `use lib/mod.nu *` loses eight categories (six that were exported plus the two opt-in); directories move. Mitigated by Task 16.
- [x] First compile of `nuplug` happens in CI; expect fix-up commits in Task 10.
- [x] New external crates: `toml`, `serde`, `serde_json` (runtime), `tempfile` (dev only).
- [ ] Feature flag: none.
- Open: `ai`/`extensions` may fail a parse-time load without their runtime dependencies; the validator will show it, decide per result.
- Open: plugin-vs-core and plugin-vs-plugin command name collisions are caught only by `validate-load.nu`, not by `nuplug`.
- Open: moving the checkout invalidates the loader's absolute paths until `plugins sync` is re-run (documented).
