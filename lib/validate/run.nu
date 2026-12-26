#!/usr/bin/env nu
# Verify that core commands actually behave, not just that they load.
# Run by file path:  nu --no-config-file lib/validate/run.nu
# Add a category by writing check-<name>.nu and listing it below (`use` is
# parse-time, so the list cannot be discovered at runtime).

use ./harness.nu *
use ./check-data.nu

def main [] {
  let results = (check-data)
  summarize $results
}
