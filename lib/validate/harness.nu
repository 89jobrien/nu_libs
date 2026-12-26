# Shared check harness. Category validators (check-*.nu) compose these commands;
# each check returns a record so results can be tallied without `mut` (closures
# cannot mutate an outer `mut`).

# [nu_lib] Run a closure as one check. Passes only if it returns exactly true;
# an error or any other value is a FAIL, with the error message as detail.
export def check [name: string, body: closure] {
  let r = (try {
    let v = (do $body)
    {ok: $v, err: ""}
  } catch {|e|
    {ok: false, err: $e.msg}
  })
  let pass = ($r.ok == true)
  {name: $name, status: (if $pass { "ok" } else { "FAIL" }), detail: $r.err}
}

# [nu_lib] Run a closure and compare its result to an expected value.
export def check-eq [name: string, body: closure, expected: any] {
  let r = (try {
    let v = (do $body)
    {got: $v, err: ""}
  } catch {|e|
    {got: null, err: $e.msg}
  })
  if $r.err != "" {
    {name: $name, status: "FAIL", detail: $r.err}
  } else if $r.got == $expected {
    {name: $name, status: "ok", detail: ""}
  } else {
    {name: $name, status: "FAIL", detail: $"expected (($expected | to nuon)), got (($r.got | to nuon))"}
  }
}

# [nu_lib] Record a command that was deliberately not exercised, with the reason.
export def skip-check [name: string, reason: string] {
  {name: $name, status: "skip", detail: $reason}
}

# [nu_lib] Print a result table and fail the run if any check failed.
export def summarize [results: list<any>] {
  print ($results | select name status detail)
  let failed = ($results | where status == "FAIL" | length)
  let passed = ($results | where status == "ok" | length)
  let skipped = ($results | where status == "skip" | length)
  print $"($passed) ok, ($failed) FAIL, ($skipped) skip"
  if $failed > 0 { error make {msg: $"($failed) check\(s) failed"} }
}
