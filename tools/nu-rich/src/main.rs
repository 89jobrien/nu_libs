//! `nu-rich`: read a JSON array of records on stdin and print a rich table.
//!
//! Cell strings may carry rich markup (`[red]failing[/]`). Columns follow the
//! key order of the first record. Columns whose every value is a number are
//! right-aligned.
//!
//! Usage: `... | to json | nu-rich [--title TEXT]`

use std::io::{self, Read};
use std::process::ExitCode;

use rich_rust::prelude::*;
use serde_json::Value;

fn cell(v: &Value) -> String {
    match v {
        Value::Null => String::new(),
        Value::String(s) => s.clone(),
        other => other.to_string(),
    }
}

fn parse_title() -> Result<Option<String>, String> {
    let mut args = std::env::args().skip(1);
    let mut title = None;
    while let Some(a) = args.next() {
        match a.as_str() {
            "--title" => {
                title = Some(args.next().ok_or("--title needs a value")?);
            }
            other => return Err(format!("unknown argument: {other}")),
        }
    }
    Ok(title)
}

fn run() -> Result<(), String> {
    let title = parse_title()?;

    let mut input = String::new();
    io::stdin()
        .read_to_string(&mut input)
        .map_err(|e| format!("reading stdin: {e}"))?;

    let parsed: Value = serde_json::from_str(&input).map_err(|e| format!("invalid JSON: {e}"))?;
    let rows = match parsed {
        Value::Array(rows) => rows,
        record @ Value::Object(_) => vec![record],
        _ => return Err("expected a JSON array of records".into()),
    };

    let Some(Value::Object(first)) = rows.first() else {
        // Nothing to draw; an empty result is not an error.
        return Ok(());
    };
    let columns: Vec<String> = first.keys().cloned().collect();

    let mut table = Table::new();
    if let Some(t) = title {
        table = table.title(t.as_str());
    }
    for name in &columns {
        let numeric = rows
            .iter()
            .all(|r| r.get(name).is_none_or(|v| v.is_number() || v.is_null()));
        let mut col = Column::new(name.as_str());
        if numeric {
            col = col.justify(JustifyMethod::Right);
        }
        table = table.with_column(col);
    }
    for row in &rows {
        table.add_row_cells(
            columns
                .iter()
                .map(|c| row.get(c).map(cell).unwrap_or_default())
                .collect::<Vec<String>>(),
        );
    }

    Console::new().print_renderable(&table);
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(msg) => {
            eprintln!("nu-rich: {msg}");
            ExitCode::FAILURE
        }
    }
}
