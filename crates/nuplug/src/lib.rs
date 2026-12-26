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
    Ok(SyncReport {
        plugins,
        loader_path: out.to_path_buf(),
        loader_changed,
    })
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
        LocalConfig {
            enable: enable.iter().map(|s| s.to_string()).collect(),
            external: Default::default(),
        }
    }

    #[test]
    fn sync_emits_only_satisfied_plugins() {
        let tmp = repo_with(&[("doob", "\"doob\""), ("gkg", "\"gkg\"")]);
        let host = FakeHost::new("macos", &["doob"], &[]);
        let sink = FakeSink::default();
        let out = Path::new("/cfg/autoload/nu_libs-plugins.nu");
        let report = sync(
            &host,
            &sink,
            tmp.path(),
            &cfg(&["doob", "gkg", "ghost"]),
            out,
        )
        .unwrap();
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
        let reports = check(
            &FakeHost::new("linux", &[], &[]),
            tmp.path(),
            &cfg(&["doob"]),
        );
        assert!(!has_skips(&reports));
        let entries = list(tmp.path(), &cfg(&["doob"]));
        assert_eq!(entries.len(), 2);
        assert!(entries.iter().find(|e| e.name == "doob").unwrap().enabled);
        assert!(!entries.iter().find(|e| e.name == "gkg").unwrap().enabled);
    }
}
