use std::process::ExitCode;

use nuplug::cli::{Command, parse_args};
use nuplug::{
    FsSink, LocalConfig, NuplugError, SyncReport, SystemHost, check, has_skips, list, load_config,
    sync,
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
    println!(
        "{}",
        serde_json::to_string(value).map_err(NuplugError::Json)?
    );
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
            Ok(if cli.strict && has_skips(&reports) {
                ExitCode::FAILURE
            } else {
                ExitCode::SUCCESS
            })
        }
        Command::Sync => {
            let out = cli
                .out
                .clone()
                .ok_or_else(|| NuplugError::Usage("--out is required for sync".into()))?;
            if cli.strict {
                let plugins = check(&host, &repo, &cfg);
                if has_skips(&plugins) {
                    print_json(&SyncReport {
                        plugins,
                        loader_path: out,
                        loader_changed: false,
                    })?;
                    return Ok(ExitCode::FAILURE);
                }
            }
            print_json(&sync(&host, &FsSink, &repo, &cfg, &out)?)?;
            Ok(ExitCode::SUCCESS)
        }
    }
}
