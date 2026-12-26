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
            return Err(NuplugError::Io {
                path: path.to_path_buf(),
                source,
            });
        }
    };
    let home = std::env::var("HOME").ok();
    parse_config(&text, home.as_deref()).map_err(|source| NuplugError::Toml {
        path: path.to_path_buf(),
        source,
    })
}

pub fn read_manifest(dir: &Path) -> Result<Manifest, NuplugError> {
    let path = dir.join("plugin.toml");
    let text = std::fs::read_to_string(&path).map_err(|source| NuplugError::Io {
        path: path.clone(),
        source,
    })?;
    parse_manifest(&text).map_err(|source| NuplugError::Toml { path, source })
}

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
        assert_eq!(
            expand_home(Path::new("~/dev/x"), home),
            PathBuf::from("/h/dev/x")
        );
        assert_eq!(expand_home(Path::new("~"), home), PathBuf::from("/h"));
        assert_eq!(
            expand_home(Path::new("/abs/x"), home),
            PathBuf::from("/abs/x")
        );
        assert_eq!(expand_home(Path::new("~/x"), None), PathBuf::from("~/x"));
    }

    #[test]
    fn config_expands_external_and_defaults() {
        let cfg = parse_config(
            "enable=[\"doob\"]\n[external]\nmagi=\"~/dev/magi/nu\"\n",
            Some("/h"),
        )
        .unwrap();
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
