# Core shell aliases: portable shortcuts for common developer tools.
#
# Load by path (NOT re-exported from mod.nu, so `use lib/mod.nu *` stays unchanged):
#   use lib/shell/aliases.nu *
#
# Tiers (only "core" lives here):
#   core      this file. Every name was checked against `use lib/mod.nu *`
#             and against binaries on PATH.
#   personal  machine-owner preferences and private tooling. Stays in the
#             local shell config.
#   machine   paths, accounts and tool choices specific to one host. Stays
#             local.
#
# Deliberately left out of core:
#   - names nu_libs already exports: rr (lib/std/nu_defs.nu), gl and gco
#     (lib/git/git.nu, different semantics from the local overrides)
#   - names that shadow a real binary on common machines: m, cb, cn, gs, gc
#   - personal: gm, ti, d, dt, ide, ocm, baml, bgen, pip, pip3, py, npm,
#     npx, pnpm, yarn, nf, dot*, looprs-op-test, ws, clear
#   - cargo-rail (cr*), ce and jci: niche, left to the local shell
#
# Tool aliases need the named tool on PATH at call time; nothing here runs
# at load time.

# -- Files
export alias ll = ls -l
export alias la = ls -la

# -- mise
export alias mr = mise run
export alias mi = mise install
export alias mt = mise tasks ls

# -- Rust / cargo
export alias x    = cargo xtask
export alias ck   = cargo check
export alias cl   = cargo clippy
export alias cf   = cargo fmt
export alias cnf  = cargo nextest run --no-fail-fast
export alias cnw  = cargo nextest run --workspace
export alias cw   = cargo watch
export alias cwc  = cargo watch -x check
export alias cwt  = cargo watch -x test
export alias cdn  = cargo deny check
export alias cau  = cargo audit
export alias cout = cargo outdated
export alias cma  = cargo machete
export alias cud  = cargo udeps
export alias ccov = cargo llvm-cov
export alias cir  = cargo insta review

# -- Git. Wrapped so flags pass through (also under `nu -c`).
# g and gb use gitoxide (gix); everything else uses git.
export alias gwl = git worktree list
export def --wrapped g   [...args] { gix ...$args }
export def --wrapped gb  [...args] { gix branch list ...$args }
export def --wrapped ga  [...args] { git add ...$args }
export def --wrapped gd  [...args] { git diff ...$args }
export def --wrapped gp  [...args] { git push ...$args }
export def --wrapped gpf [...args] { git push --force-with-lease ...$args }

# [nu_lib] Stash, pull --rebase, pop the stash, then push
export def gitgood [] {
    git stash
    git pull --rebase
    git stash pop
    git push
}

# -- GitHub CLI
export alias ghst   = gh auth status
export alias ghrepo = gh repo view --web
export alias ghpr   = gh pr create
export alias ghprv  = gh pr view
export alias ghprw  = gh pr view --web
export alias ghiss  = gh issue list
export alias ghrun  = gh run list

# -- Docker
export alias dps   = docker ps
export alias dpsa  = docker ps -a
export alias di    = docker images
export alias dstop = docker stop
export alias drm   = docker rm
export alias drmi  = docker rmi
export alias drmif = docker rmi -f

# -- Kubernetes
export alias kctx  = kubectl config current-context
export alias kpods = kubectl get pods -A
