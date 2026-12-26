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
        Some(other) => {
            return Err(NuplugError::Usage(format!(
                "unknown subcommand `{other}`\n{USAGE}"
            )));
        }
        None => return Err(NuplugError::Usage(USAGE.to_string())),
    };
    let mut cli = Cli {
        command,
        config: None,
        repo: None,
        out: None,
        strict: false,
    };
    while let Some(flag) = iter.next() {
        match flag.as_str() {
            "--strict" => cli.strict = true,
            "--config" => cli.config = Some(value(&mut iter, flag)?),
            "--repo" => cli.repo = Some(value(&mut iter, flag)?),
            "--out" => cli.out = Some(value(&mut iter, flag)?),
            other => {
                return Err(NuplugError::Usage(format!(
                    "unknown flag `{other}`\n{USAGE}"
                )));
            }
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
        let cli = parse_args(&args(&[
            "sync", "--config", "c.toml", "--repo", "/r", "--out", "/o.nu", "--strict",
        ]))
        .unwrap();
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
