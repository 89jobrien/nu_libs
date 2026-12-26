# Behavioural checks for lib/data. Returns result records; run via run.nu.
use ../data/mod.nu *
use ./harness.nu *

export def main [] {
  [
    (check-eq "typeof int" { 42 | typeof } "int")
    (check-eq "typeof record" { {a: 1} | typeof } "record")
    (check-eq "base64_encode hello" { base64_encode "hello" } "aGVsbG8=")
    # Composition: the hand-rolled encoder must agree with the builtin.
    (check "base64_encode matches builtin encode base64" {
      ["a" "ab" "abc" "hello world"] | all {|s| (base64_encode $s) == ($s | encode base64) }
    })
    (check-eq "number-format groups thousands" {
      number-format 1234567 | ansi strip | str replace -a " " ","
    } "1,234,567")
    (check-eq "number-format honours decimal_digits" {
      number-format --decimal_digits 2 1234567.891 | ansi strip | split row "." | last | str length
    } 2)
    (check-eq "to ini writes a section" { {sec: {a: 1, b: "x"}} | to ini } "[sec]\na=1\nb=x")
    (check-eq "from env parses pairs" { "A=1\nB=two" | from env } {A: "1", B: "two"})
    (check-eq "parse-indent nests a deeper level" {
      ["a" "  b" "    c" "d"] | parse-indent
    } {a: {b: {c: {}}}, d: {}})
    # Known bug: a sibling at the same indent as the previous child is hoisted
    # to the top level (got {a: {b: {}}, c: {d: {}}}).
    (check-eq "parse-indent keeps same-depth siblings" {
      ["a" "  b" "  c" "d"] | parse-indent
    } {a: {b: {}, c: {}}, d: {}})
    (check-eq "structured-type list" { [1 2] | structured-type } {list: 2})
  ]
}
