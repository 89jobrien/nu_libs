# `nu_libs` Shell Centralization Design

**Date:** 2026-12-07
**Status:** Choice A approved — curated `nu_libs::shell` + thin local shell
**Scope:** Nushell + `nu_libs` only. `notfiles`, `notfiles-config`, and other dotfiles tooling are unrelated and excluded.

## Goal

Move as much reusable shell logic as possible into `~/dev/nu_libs`, while keeping local shell configuration thin, portable, testable, and safe. Shared modules live in `nu_libs`; machine-local values, secrets, PATH, and overrides remain in the user's shell layer.

Success criteria:

- One reusable source for shared commands, hooks, aliases, keybindings, shell defaults, and vendor-init calls.
- No personal absolute paths in portable modules unless injected.
- No secrets in `nu_libs`.
- No forced enabling of optional external tools.
- Existing local commands keep working during incremental migration.
- Existing in-flight work in `nu_libs` and local shell is not overwritten.
- Shell behavior is verified in real interactive Nushell, not only `nu -c`.

## Current state (verified)

- **Nushell:** 0.117.0.
- **Live shell:** `~/.config/nushell`; `config.nu`, `env.nu`, `lsp.nu`, `autoload/`, `scripts/`.
- **`nu_libs`:** `~/dev/nu_libs`; `lib/`, `completions/`, `scripts/`, `docs/`, `src/`, `Cargo.toml`, `README.md`, `CLAUDE.md`.
- **`nu_libs` loading:** `~/.config/nushell/autoload/nu_libs.nu` currently `use`s `~/dev/nu_libs/lib/mod.nu *`, separate `lib/ai`, `lib/ui/pick`, generated `nu_libs` completions, `lib/mod` also loads many categories, plus `NU_LIB_DIRS` attempts.
- **Currently loaded:** 109 aliases + 359 customs in fresh interactive shell; `sync-carapace-specs` available.
- **Hardcoded in current `nu_libs` loader:** `~/dev/nu_libs`, `~/nu_libs`, generated completions; `~/nu_libs` does not currently exist; actual repo is `~/dev/nu_libs`.
- **Repo state:** `nu_libs` on `main`, not clean; existing modified files under `lib/`. Do not stage or overwrite those. No commit performed.
- **`nu -c`:** does **not** read `env.nu`/`config.nu` in Nushell 0.117; `nu -i -c` tested insufficient; `nu -i -e` + real interactive `nu` load config. Aliases/customs are parse-time; `nu -c 'source X; name'` does not expand an alias added by `source` in the same string. `def --wrapped` may be needed for agent/non-interactive calls.
- **Unrelated correction:** `notfiles` is not connected to Nushell or `nu_libs` for this work; all `notfiles*`, `nf`, `dotfiles*`, `dfr`, `dfj`, `dot*`, `nf`, etc. references are out of scope.

## Target architecture

```text
nu_libs                         shared reusable modules + tests
  lib/shell/                    Nushell shell integration
    mod.nu
    commands.nu                 portable commands
    aliases.nu                  curated shared aliases + wrapped commands
    hooks.nu                    direnv/nuenv/toolkit/PWD/pre-prompt helpers
    keybindings.nu              reusable keybindings
    vendor.nu                   starship/zoxide/mise/atuin/carapace init
    session-guard.nu            drift checker, injected checks + baseline
    apply.nu                    `def --env apply [...]`
  lib/...                       existing domain modules; reuse, don't duplicate

local shell                     thin machine-specific layer
  source/use                    load nu_libs
  apply-config                  choose shared defaults + local overrides
  env.nu                        PATH + machine env + secrets
  local aliases/hooks           personal machine aliases + hooks
  *.local.nu / overrides        untracked local customizations
```

### Public API shape (tentative, for implementation planning)

```nu
# `nu_libs.nu` currently does: `use ~/dev/nu_libs/lib/mod.nu *`
# `lib/mod.nu` would re-export `lib/shell/mod.nu`.
# `use` is parse-time; this example does not claim runtime `let root + use` works.

nu_libs::shell::apply {            # actual module namespace/name TBD
  home: $nu.home-dir
  os: $nu.os-info
  editor: ($env.EDITOR? | default "hx")
  enable: [commands aliases hooks keybindings vendor carapace settings]
  disable: []                      # local choice
  extra-keybindings: []
  extra-pwd-hooks: []
  extra-pre-prompt: []
  overrides: {}                    # shallow/deep merge policy TBD
}
```

Mutation of `$env.config`, `$env.PATH`, hooks, etc. requires `def --env`; do not hide side effects in ordinary `def`. `apply` should compose, not unconditionally overwrite local hooks. Existing `NUSHELL_CONFIG_SOURCED` idempotency guard should be reviewed rather than assumed correct.

## Inventory / migration map

### Move directly or harvest first (low risk)

- `did-you-mean` — command-not-found hook; check name collisions.
- `nuenv` — per-directory `.env.nu`; preserve blocked-file semantics.
- `toolkit-hook` — per-directory `toolkit.nu`; preserve `tk` prefix + no repeated hook accumulation.
- `toolkit-global` **only after removing hardcodes**; currently `/Users/joe`, `~/dev`, `notfiles-config`, `doob`, `gh`.
- `navi_widget` — optional `navi`; add `which navi` guard; preserve Ctrl+G behavior + commandline restoration.
- `cheat` — parameterize cheats directory; currently `~/.local/share/navi/cheats/personal`.
- `mkcd`, `dirsize`, `klogs`, `sync-direnv`, `go`, `get-env`, `set-env`, `unset-env`, `_git_gh`, `oprun`. Check `nu_libs` first for duplicates.
- `libs` — introspection for `nu_libs`; make root injectable instead of hardcoded `~/dev/nu_libs`.
- Shared `settings` — reusable `$env.config` defaults, merge local overrides; don't force personal color choices unless selected.
- Shared keybindings — Ctrl+F / Ctrl+G + stock preservation; append, don't replace local keybindings.
- `zoxide`, `broot`, `open-knowledge`, `naptrace`, `tailscale`, `audit`, `session-guard`, `op-plugins`, `op-secrets`, `openai`, `nuenv`, etc. only after API + dependency review; most are not drop-in.

### Portable aliases candidates

Safe core: `ll`, `la`, `rr`, `mkcd`, `m`, `mr`, `mi`, `mt`, `x`, `cb`, `ck`, `cl`, `cf`, `cn`, `cnf`, `cnw`, `cw`, `cwc`, `cwt`, `cir`, `cma`, `cau`, `cdn`, `cout`, `cud`, `ccov`, `g*`, `gh*`, `dt`, `kctx`, `kpods`, `colima*`, `dps`, `dpsa`, `di`, `dstop`, `drm`, `drmi`, `drmif`, `dstop`, `z*`.

Keep local/personal: `ocm`, `ide`, `dot*`, `nf`, `dfr`, `dfj`, `not*`, `n`, `nf`, `obfs`, `baml`, `bgen`, `pip`, `pip3`, `pnpm`, `yarn`, `npm`, `npx`, `py`, `clear`, `looprs-op-test`, `ws`, `tk` local toolkits, `gm`, `d`, `ti`, and anything machine/path/account specific.

Do **not** bulk re-export. `nu_libs` warns `lib/task/task.nu` exports `kill`, shadowing built-in `kill` at parse time. Check `kill`, `clear`, `go`, `pwd`, `banner`, `add`, `add-hook`, `hook`, `pick`, `br`, `z`, `zi`, `ws`, `cheat`, `task`, `just`, `cargo`, `gh`, `docker`, `go`, `m`, `n`, etc.

### Shadowing hazard

Because Nushell resolves aliases/customs at **parse time**, order matters. Shared modules must not accidentally shadow built-ins, vendor-generated commands (`__zoxide_*`, `_atuin_*`, `banner`, `pwd`), or local commands. `def --wrapped` can preserve arbitrary flags; aliases are REPL-only in agent/non-interactive contexts per `op-plugins`; `def --wrapped` customs are preferable for `nu -c` agent calls. Local commands remain the migration fallback.

### `nu_libs` loader changes — careful: Nushell `use` is parse-time

**Safe first step (repo checkout remains `~/dev/nu_libs`):**

1. Add `nu_libs/lib/shell/`; `lib/mod.nu` `export use ./shell/mod.nu *`.
2. Leave existing `const NU_LIBS = "~/dev/nu_libs/lib/mod.nu"` + static `use`s intact. Do **not** replace with `let root` + `use $root`; current `nu_libs.nu` comments explicitly say `use` requires a static path known at parse time.
3. `const` cannot reference `$env`. Keep checkout relocation out of this migration unless separately verified.
4. Replace invalid `$env.NU_LIB_DIRS ++= glob ~/nu_libs/*` with nothing, or with inclusion of an actually existing directory only if required. `~/nu_libs` currently does not exist. `NU_LIB_DIRS` inclusion must happen early enough (`env.nu`, or generated shim), not assumed inside `nu_libs.nu`.
5. Keep generated `nu_libs` completions explicit; complete inventory must not rely on stale hardcoded names.
6. Keep separate `lib/ai`, `lib/ui/pick`, `lib/extensions` handling explicit.
7. Fix incidental hardcoded `/Users/joe/dev/nu_libs` in comments/docs and runtime code where appropriate; no scope creep into unrelated in-flight files.

**Optional checkout relocation = separate spike, not a one-line `NU_LIBS_HOME`.** Tested `overlay use $p` → `nu::shell::not_a_constant` (`Value is not a parse-time constant`); command discovery also needs parse-time names. Candidates only if requirement is real: render a generated `nu_libs-loader.nu` containing literal absolute `use`/completion paths at startup, `source` that generated loader via supported parse-time source mechanics, or resolve `nu_libs` through `NU_LIB_DIRS`. A shared _contents_ migration does not require checkout relocation.

## Hooks / shell integration

Reusable logic in `nu_libs`; local registration in thin shell.

- `PWD` hooks: `nuenv-hook`, `toolkit-hook`, `sync-direnv`, `__zoxide_hook`, doob-overdue removed from shared core unless generalized. `nu_libs` hook helpers should return `{condition, code}` / closures compatible with Nushell 0.117, not `source` unchecked user files. Preserve blocked `.env.nu`, content hashes, `.envrc`, `.env`, `.env.nu`, `toolkit.nu` behavior where relevant.
- `pre_prompt`: `sync-direnv`, optional atuin/mise generated hooks, local extras; append not overwrite.
- `env_change`, `display_output`, `command_not_found`, keybindings: merge not replace; `command_not_found = (use ...did-you-mean.nu; hook)` equivalent can point to `nu_libs`.
- Vendor init: conditional `starship`, `zoxide`, `mise`, `atuin`, `carapace`, `direnv`, `fzf`, `navi`, `broot`, `zellij`, `op`; generated scripts refreshed per machine/version; vendor autoload ordering respected; don't run expensive tools unconditionally.
- Secrets hooks stay separate from reusable shell hooks. `op-secrets` `load-env`, cache semantics, `op inject`, fail-safe rejection of raw `op://`, hash invalidation, TTL, permissions `chmod 600`, `OP_ACCOUNT`, cache path, `~/.secrets`, `OP_*` all preserve currently designed behavior if moved; only the module code moves, not values.
- Session guard (optional): inject checked files, required env keys, baseline path, drift output; don't hardcode `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `~/.mise.toml`, `~/dev`, `.envrc`, `.env`, `.session-baseline.json`.

## Secrets / safety

- Never commit secrets, secret values, personal `op://` vault contents, auth tokens, generated caches, or `~/.secrets`.
- Shared `op-secrets` module would read local `~/.secrets`; it would not ship it.
- `op inject` uses one `op` process; account configured locally (`OP_ACCOUNT`, `--account=...` only if injected); no raw `op://` env vars; unresolved vars rejected/dropped; `op inject` failure keeps plain vars + omits unresolved `op://`, doesn't clobber working `gh` keyring auth.
- `op-plugins` `gh` wrapper unsets `GH_TOKEN`, `GITHUB_TOKEN`, `GH_AUTH_TOKEN` before `^gh`; `cargo publish` `op plugin run` optional; `^gh`/`^cargo` bypasses documented.
- SOPS (`~/.config/sops/age/keys.txt`, `SOPS_AGE_KEY_FILE`, `MISE_SOPS_AGE_KEY_FILE`) separate; local bootstrap `~/.config/dev-bootstrap/secrets.env` separate.
- No printing secret values during verification; only presence, key names, counts, hashes where safe.

## Portability constraints

Shared `nu_libs` modules must not require `~/dev`, `~`, `/Users/joe`, `/opt/homebrew`, `~/.dotfiles-tools`, `notfiles*`, `my.1password.com`, `VBRT…`, `op://` concrete refs, or your `nu_libs` checkout location. Inject roots + optional tools; `$env`, not `const`, for runtime values. `const` cannot reference `$env`. Handle missing optional tools/binaries/files; silently no-op only when safe; no Python/perl; Nushell syntax per `nu_libs/CLAUDE.md`; no bash-isms; no `cd` in orchestration; no `grep/cat/find/ls/sed/head/tail` shell alternatives in repo workflows unless repo docs explicitly allow; every Bash tool call in this agent harness is `nu -c`, but verification for shell config uses `nu -i -e`. (Repo-local commands in `nu_libs/CLAUDE.md` take precedence.)

**Not portable currently** in local pieces: hardcoded `/Users/joe`, `~/dev`, `~/dev/notfiles`, `~/dev/notfiles-config`, `~/.dotfiles-tools`, `~/.config`, `~/.local`, `~/.secrets`, `~/.cache`, `~/Library`, `/opt/homebrew`, `/bin`, `/usr`, `/var`, macOS `pgrep`, `mktemp`, `chmod`, Homebrew, Nix, Mise, Bun, Colima, Docker, Kubernetes, Tailscale, Zellij, Broot, Navi, Atuin, Starship, Carapace, `pj`, `pyroclear`, `obfsck`, `doob`, `godmode`, `taskit`, `crs`, `op`, `nuenv`, `naptrace`, `open-knowledge`, etc. Either inject, guard, or leave local.

## Migration phases

1. **Snapshot + conflict check.** `git status`, list existing exports, search `nu_libs` for name collisions. Do not stage/commit user changes. Preserve current `~/.config/nushell` backup. No deletion until equivalence proven.
2. **Foundation.** Add `nu_libs/lib/shell/` + `mod.nu`; no personal content. Export `shell` from `nu_libs/lib/mod.nu`. Keep checkout root + static `use`s unchanged; fix invalid `~/nu_libs` `NU_LIB_DIRS` append only by removing it or replacing it after verification. Validate `nu --no-config-file -c 'use <file>'` + repo validation.
3. **Pure commands.** Move low-risk `mkcd`, `dirsize`, `get-env`, `set-env`, `unset-env`, `sync-direnv`, `go`, `klogs`, `did-you-mean`, `_git_gh`, `nuenv`, `toolkit-hook`, `navi_widget`, `cheat`, etc. only after checking `nu_libs` duplicates. Wrapper local aliases first; remove local originals only after test.
4. **Aliases.** Split `aliases-core`, `aliases-personal`, `aliases-machine`. Move curated shared aliases; test `scope aliases`, `scope commands`, `help commands`, shadowing, `nu -c` behavior. Preserve local `*.local.nu`.
5. **Hooks + keybindings + settings.** Reusable `apply-*`; merge local hooks; guard accumulation; preserve `NUSHELL_CONFIG_SOURCED` semantics or replace deliberately. Verify `PWD`, `pre_prompt`, `display_output`, `command_not_found`, `hooks.env_change`, `keybindings`, `completions`.
6. **Vendor + completions.** Move conditional vendor init; generated `nu_libs/completions` + Carapace specs; `sync-carapace-specs`; test missing binaries + fresh shells.
7. **Opt-in integrations.** `session-guard`, `op-secrets`, `op-plugins`, `nuenv`, `toolkit`, `zoxide`, `broot`, `navi`, `audit`, etc. as separate slices. Keep local secrets + machine config.
8. **Cleanup.** Remove local originals only after tests; remove `.DS_Store`, backups, stale `~/nu_libs`, `~/.dotfiles-tools` refs only in scope. Don't delete anything user didn't authorize.
9. **Verify.** Fresh `nu -i`, `nu -i -e`, `nu -c`, scripts; no startup errors; `scope` counts; alias/custom sample; hooks count + no duplicates after repeated `source`; syntax checks; repo test suites; check diff only intended files; no secret scan output leaks.
10. **Docs.** Update `nu_libs/README.md`, `nu_libs/CLAUDE.md`, local shell comments, `docs/plans`; document `apply` API, local overrides, opt-ins, `nu -c` caveat, rollback. Document checkout relocation separately only if the parse-time-loading spike succeeds.

## Testing requirements

- Nu syntax `nu --no-config-file -c 'use <file>'`, `nu --no-config-file` category validation per `nu_libs/CLAUDE.md`, `nu_libs` validators `lib/sys` only if touched.
- Fresh interactive `nu -i`, `nu -i -e`, real REPL; separately `nu -c`, `nu -i -c` (known not to load config in Nushell 0.117), `nu -c 'source X; ...'`; script mode.
- Clean machine simulation: no optional tools, no `~/.secrets`, no SOPS, no `nu_libs` extras, alternate `$env.HOME`, alternate checkout location only if checkout relocation is implemented, macOS + POSIX + Windows consideration; absolute homebrew removal; no generated cache.
- Repeated `source` / `rr` / `exec nu`; no hook/keybinding accumulation; local overrides merge; alias/custom shadowing; `def --wrapped`; `@completion-fn`.
- Secrets tests with placeholders only; unresolved `op://`, `op inject` success/failure, cache hit/miss/TTL/hash invalidation, `chmod 600`, no secret echoing, `gh` sanitizer, `cargo publish`, `op account`; no actual secrets.
- Regression: existing `nu_libs` in-flight changes unaffected; local aliases still available; `sync-carapace-specs`; `nu_libs::ai`, `lib/ui/pick`, generated completions, `nuenv`, `toolkit`, `zoxide`, `direnv`, `nu -c`, hooks, keybindings; startup-time smoke.

## Error handling

- Missing `nu_libs` checkout / unsupported checkout relocation → clear error + local fallback; don't break basic shell startup.
- Missing optional binary/module/file → `which`, `path exists`, `try`, `do -i`, or guard; distinguish safe skip vs. real config error. Don't use `try` to hide syntax errors in your own modules.
- `source autoload/op-secrets.nu` class failure: required module inside `config.nu` aborts whole file in Nushell; required `nu_libs` module must fail clearly, optional `nu_libs` features separately loaded.
- Secrets failure → don't emit raw `op://`; don't clobber working auth; don't cache partial failures.
- Hook merge failure / name collision → report command name + existing provider; don't overwrite local.
- `nu -c` alias/custom not found → explicitly say `nu -c` doesn't read config; use interactive, `def --wrapped`, full command, `source`, or adjust harness; don't "fix" by hiding.

## Non-goals / keep out

- Any `notfiles`, `notfiles-config`, `nf`, `dotfiles`, `dotfiles-tools`, `dfr`, `dfj`, `dot*`, `nf`, `nf`, `nf` migration.
- Moving secrets, actual `op://` values, generated caches, machine history, personal `~/.secrets`, account IDs (unless injected), SOPS keys.
- Replacing Nushell built-ins, rewriting `nu_libs` `lib/ai`, or moving `lib/extensions`.
- Changing global harness rules, `CLAUDE.md`, hooks outside `nu_libs`, or local PATH/secrets.
- Implementation in this brainstorming phase; choice A is approval to create plan, not permission to edit code.
- Cleanup / commits unless separately approved; preserve existing in-flight changes.

## Risks / open questions for implementation planning

1. Exact module namespace + `apply` API, shallow vs. deep override merge, `disable`/`enable`, idempotency.
2. `nu_libs` + local shell repo branch/worktree to avoid in-flight changes; current `nu_libs` on `main`, dirty; don't commit on wrong branch.
3. What stays in `nushell-app-support` vs `~/.config/nushell`; don't assume `notfiles`.
4. `session-guard` required keys/checks; `op-secrets` `OP_ACCOUNT` source + cache permissions.
5. Vendor init ordering, generated completions ordering, zoxide + atuin + mise conflicts, `kill` shadowing, `clear`, `go`, `gh`, `cargo`, `docker`, `mkcd`, `hook`, `pick`.
6. Portability `os-info`, path separators, symlink semantics, `path expand`, `path expand -n`, `path exists`, `glob`, temp dirs, terminal features.
7. `nu -c` vs `nu -i -c` vs `nu -i -e`; agent harness runs `nu -c`, so shared aliases may not help agent calls unless wrappers/customs + explicit sourcing are used.
