# [nu_lib] gh-open — open PR and issue overviews via the GitHub CLI

use ../ui/rich.nu [rich-table rich-markup rich-escape]

# Wrap text in an ANSI color
def paint [color: string, text: string] {
    $"(ansi $color)($text)(ansi reset)"
}

# Color a check state: red failing, yellow pending, green passing
def paint-checks [state: string] {
    match $state {
        'failing' => (paint red $state)
        'pending' => (paint yellow $state)
        'passing' => (paint green $state)
        _ => (paint dark_gray $state)
    }
}

# Days since an ISO timestamp, rounded down
def days-since [ts: string] {
    ((date now) - ($ts | into datetime)) / 1day | math floor | into int
}

# Show '-' for an empty string
def or-dash [s: string] {
    if ($s | is-empty) { '-' } else { $s }
}

# Collapse a PR's statusCheckRollup into one of: none, failing, pending, passing
def check-state [rollup: list] {
    if ($rollup | is-empty) { return 'none' }
    let kinds = $rollup | each {|c|
        let fields = [
            ($c | default '' conclusion | get conclusion | str uppercase)
            ($c | default '' state | get state | str uppercase)
            ($c | default '' status | get status | str uppercase)
        ]
        if ($fields | any {|f| $f in ['FAILURE' 'ERROR' 'TIMED_OUT' 'ACTION_REQUIRED' 'CANCELLED' 'STARTUP_FAILURE'] }) {
            'failing'
        } else if ($fields | any {|f| $f in ['PENDING' 'IN_PROGRESS' 'QUEUED' 'WAITING' 'REQUESTED' 'EXPECTED'] }) {
            'pending'
        } else {
            'passing'
        }
    }
    if 'failing' in $kinds { 'failing' } else if 'pending' in $kinds { 'pending' } else { 'passing' }
}

# Repos to offer: the GitHub remote of every checkout directly under ~/dev
def "nu-complete gh-open repo" [] {
    glob ($env.HOME | path join dev '*' '.git')
    | each {|g|
        let dir = $g | path dirname
        let res = do { ^git -C $dir remote get-url origin } | complete
        if $res.exit_code != 0 { return null }
        $res.stdout | str trim | parse --regex 'github\.com[:/](?<slug>[^/]+/[^/]+?)(?:\.git)?$' | get slug?.0?
    }
    | compact
    | uniq
    | sort
}

# Labels of the repo in the current directory
def "nu-complete gh-open label" [] {
    let res = do { ^gh label list --json name --limit 200 } | complete
    if $res.exit_code != 0 { return [] }
    $res.stdout | from json | get name
}

# [nu_lib] List open pull requests with review, CI, and idle-time state
export def gh-open-prs [
    --repo: string@"nu-complete gh-open repo"  # owner/name; defaults to the repo in the current directory
    --limit: int = 100      # maximum PRs to fetch
    --stale-days: int = 14  # flag PRs idle for at least this many days
    --json                  # return the rows unrendered (pipe to `to json` for text)
    --rich                  # render with the nu-rich binary (see lib/ui/rich.nu)
] {
    let repo_args = if ($repo | is-empty) { [] } else { ['--repo' $repo] }
    let res = do {
        ^gh pr list --state open --limit ($limit | into string) --json 'number,title,author,isDraft,reviewDecision,statusCheckRollup,updatedAt,headRefName,url' ...$repo_args
    } | complete
    if $res.exit_code != 0 { error make { msg: ($res.stderr | str trim) } }

    let rows = $res.stdout | from json | each {|pr|
        let idle = days-since $pr.updatedAt
        {
            number: $pr.number
            title: $pr.title
            author: $pr.author.login
            draft: $pr.isDraft
            review: (if ($pr.reviewDecision | is-empty) { '-' } else { $pr.reviewDecision })
            checks: (check-state ($pr.statusCheckRollup | default []))
            idle_days: $idle
            stale: ($idle >= $stale_days)
            branch: $pr.headRefName
            url: $pr.url
        }
    } | sort-by idle_days --reverse

    if $json { return $rows }
    if $rich {
        $rows | each {|r|
            let check_style = match $r.checks { 'failing' => 'red', 'pending' => 'yellow', 'passing' => 'green', _ => 'dim' }
            $r
            | update title (rich-escape $r.title)
            | update branch (rich-escape $r.branch)
            | update checks (rich-markup $check_style $r.checks)
            | update stale (if $r.stale { rich-markup 'bold red' 'yes' } else { '-' })
            | update draft (if $r.draft { rich-markup 'dim' 'yes' } else { '' })
        } | rich-table --title 'Open pull requests'
        return
    }
    $rows | each {|r|
        $r
        | update checks (paint-checks $r.checks)
        | update stale (if $r.stale { paint red 'yes' } else { '-' })
        | update draft (if $r.draft { paint dark_gray 'yes' } else { '' })
    }
}

# [nu_lib] List open issues with labels, assignees, and idle-time state
export def gh-open-issues [
    --repo: string@"nu-complete gh-open repo"   # owner/name; defaults to the repo in the current directory
    --limit: int = 100      # maximum issues to fetch
    --label: string@"nu-complete gh-open label" # only issues carrying this label
    --stale-days: int = 30  # flag issues idle for at least this many days
    --json                  # return the rows unrendered (pipe to `to json` for text)
    --rich                  # render with the nu-rich binary (see lib/ui/rich.nu)
] {
    let repo_args = if ($repo | is-empty) { [] } else { ['--repo' $repo] }
    let label_args = if ($label | is-empty) { [] } else { ['--label' $label] }
    let res = do {
        ^gh issue list --state open --limit ($limit | into string) --json 'number,title,author,labels,assignees,createdAt,updatedAt,url' ...$repo_args ...$label_args
    } | complete
    if $res.exit_code != 0 { error make { msg: ($res.stderr | str trim) } }

    let rows = $res.stdout | from json | each {|issue|
        let idle = days-since $issue.updatedAt
        {
            number: $issue.number
            title: $issue.title
            author: $issue.author.login
            labels: (or-dash ($issue.labels | get name | str join ', '))
            assignees: (or-dash ($issue.assignees | get login | str join ', '))
            age_days: (days-since $issue.createdAt)
            idle_days: $idle
            stale: ($idle >= $stale_days)
            url: $issue.url
        }
    } | sort-by idle_days --reverse

    if $json { return $rows }
    if $rich {
        $rows | each {|r|
            $r
            | update title (rich-escape $r.title)
            | update labels (rich-markup 'cyan' (rich-escape $r.labels))
            | update stale (if $r.stale { rich-markup 'bold red' 'yes' } else { '-' })
        } | rich-table --title 'Open issues'
        return
    }
    $rows | each {|r|
        $r
        | update labels (paint cyan $r.labels)
        | update stale (if $r.stale { paint red 'yes' } else { '-' })
    }
}
