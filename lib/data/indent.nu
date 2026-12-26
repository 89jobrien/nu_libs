# [nu_lib] Parse piped-in indented lines into a nested record tree keyed by indent depth.
export def parse-indent [] {
    let n = $in
    # Stack of ancestors: each line's parents are the entries indented less than it.
    mut stack = []
    mut r = {}
    for i in $n {
        let s = ($i | str trim)
        let c = ($i | parse -r '^(?<i>\s+)' | get i.0? | default '' | str length)
        $stack = ($stack | where indent < $c | append {indent: $c, name: $s})
        $r = ($r | upsert ($stack | get name | into cell-path) {})
    }
    $r
}
