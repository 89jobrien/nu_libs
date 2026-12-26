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
                found.insert(
                    key.clone(),
                    Found {
                        key,
                        manifest: read_manifest(&dir),
                        dir,
                    },
                );
            }
        }
    }
    for (key, dir) in &cfg.external {
        found.insert(
            key.clone(),
            Found {
                key: key.clone(),
                manifest: read_manifest(dir),
                dir: dir.clone(),
            },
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
    reports
        .iter()
        .any(|r| matches!(r.status, PluginStatus::Skipped { .. }))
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
        Found {
            key: key.into(),
            dir: PathBuf::from(format!("/r/lib/plugins/{key}")),
            manifest: Ok(manifest),
        }
    }

    fn cfg(enable: &[&str]) -> LocalConfig {
        LocalConfig {
            enable: enable.iter().map(|s| s.to_string()).collect(),
            external: Default::default(),
        }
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
        let f = [found(
            "doob",
            m("doob", Some(&["macos"]), &["doob"], &["T"]),
        )];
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
        assert_eq!(
            reason(&r[0]),
            &SkipReason::PlatformMismatch {
                host: "linux".into()
            }
        );
    }

    #[test]
    fn missing_bin_then_env() {
        let f = [found("a", m("a", None, &["tool"], &["TOKEN"]))];
        let r = resolve(&FakeHost::new("linux", &[], &[]), &cfg(&["a"]), &f);
        assert_eq!(
            reason(&r[0]),
            &SkipReason::MissingBin {
                name: "tool".into()
            }
        );
        let r = resolve(&FakeHost::new("linux", &["tool"], &[]), &cfg(&["a"]), &f);
        assert_eq!(
            reason(&r[0]),
            &SkipReason::MissingEnv {
                name: "TOKEN".into()
            }
        );
    }

    #[test]
    fn invalid_manifest_and_name_mismatch() {
        let bad = Found {
            key: "bad".into(),
            dir: PathBuf::from("/r/bad"),
            manifest: Err(NuplugError::Usage("boom".into())),
        };
        let mismatch = found("x", m("y", None, &[], &[]));
        let r = resolve(
            &FakeHost::new("linux", &[], &[]),
            &cfg(&["bad", "x"]),
            &[bad, mismatch],
        );
        assert!(
            matches!(reason(&r[0]), SkipReason::InvalidManifest { detail } if detail.contains("boom"))
        );
        assert!(
            matches!(reason(&r[1]), SkipReason::InvalidManifest { detail } if detail.contains("does not match"))
        );
    }

    #[test]
    fn enable_list_is_deduped_and_sorted() {
        let f = [
            found("a", m("a", None, &[], &[])),
            found("b", m("b", None, &[], &[])),
        ];
        let r = resolve(
            &FakeHost::new("linux", &[], &[]),
            &cfg(&["b", "a", "a"]),
            &f,
        );
        let names: Vec<&str> = r.iter().map(|p| p.name.as_str()).collect();
        assert_eq!(names, ["a", "b"]);
        assert!(!has_skips(&r));
    }

    #[test]
    fn report_serializes_flat() {
        let r = skipped(
            "a",
            PathBuf::new(),
            SkipReason::MissingBin { name: "x".into() },
        );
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
        std::fs::write(
            bundled.join("plugin.toml"),
            "name=\"doob\"\nsummary=\"b\"\n",
        )
        .unwrap();
        std::fs::create_dir_all(repo.join("lib/plugins/nomanifest")).unwrap();
        let ext = tmp.path().join("ext");
        std::fs::create_dir_all(&ext).unwrap();
        std::fs::write(
            ext.join("plugin.toml"),
            "name=\"doob\"\nsummary=\"external\"\n",
        )
        .unwrap();
        let mut c = cfg(&["doob"]);
        c.external.insert("doob".into(), ext.clone());
        c.external
            .insert("broken".into(), tmp.path().join("missing"));
        let found = discover(repo, &c);
        let doob = found.iter().find(|f| f.key == "doob").unwrap();
        assert_eq!(doob.dir, ext);
        assert_eq!(doob.manifest.as_ref().unwrap().summary, "external");
        assert!(
            found
                .iter()
                .find(|f| f.key == "broken")
                .unwrap()
                .manifest
                .is_err()
        );
        assert!(found.iter().all(|f| f.key != "nomanifest"));
    }
}
