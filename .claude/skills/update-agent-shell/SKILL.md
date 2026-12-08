---
name: update-agent-shell
description: Update the agent-shell Emacs package to the latest MELPA version, upgrading its implicit dependencies (shell-maker, acp) FIRST, live in the user's running Emacs via emacsclient, without blocking the UI. Use when the user says "/update-agent-shell", "update agent-shell", "bump agent-shell", "get agent-shell latest from melpa", or asks to upgrade agent-shell and its deps.
---

# /update-agent-shell

Upgrade `agent-shell` and its implicit dependencies to the latest MELPA
versions, in the user's **already-running** Emacs, via `emacsclient` — without
popping a blocking prompt into their session.

`agent-shell` is xenodium's package. Its config lives at
`packages/dg-agent-shell.el`. Its implicit deps are **`shell-maker`** and
**`acp`** (also xenodium). Only `shell-maker` is `:ensure t` in the config;
`acp` is transitive.

## Why deps first (the trap)

New `agent-shell` releases regularly bump the **minimum** `shell-maker` version
(seen in the wild: 0.93.1 → 0.93.5). If you upgrade `agent-shell` alone, its
`Package-Requires` floor is no longer satisfied and it breaks on load. So the
order is always: **`acp` → `shell-maker` → `agent-shell`** (deps first,
dependent last), and you must confirm the new agent-shell's `shell-maker` /
`acp` floors are actually met before finishing.

## Hard rules

- **Deps before dependent.** Install `acp`, then `shell-maker`, then
  `agent-shell`. Never agent-shell first.
- **One package per `emacsclient` eval.** A single batched `package-install` of
  all three once died with `*ERROR*: Quit` after only `acp` landed — a blocking
  minibuffer prompt in the live UI interrupted the user. Installing one at a
  time avoids it. Wrap each in `condition-case` so a failure returns a string
  instead of hanging.
- **Never leave a prompt blocking the user's minibuffer.** Suppress interactive
  prompts during install (see step 3) so nothing waits on the user.
- **Don't delete old version dirs** without asking. `package.el` auto-selects
  the highest version on startup, so stale dirs are harmless clutter.
- **Config file needs no edits** — `shell-maker` is already `:ensure t`; `acp`
  is pulled transitively. Do not touch `dg-agent-shell.el` unless the user asks.

## Steps

### 1. Find the running Emacs socket

```bash
SOCK=$(find /var/folders -name "emacs*" -type d 2>/dev/null | head -n1)/server
```

Always run `emacsclient` with `timeout 15s` (longer — up to 90s — for the
byte-compiling installs) so a stuck call can't block this session either.

### 2. Refresh archives, then inspect what's available + the new floors

```bash
timeout 60s emacsclient -s "$SOCK" --eval \
  '(progn (require (quote package)) (package-refresh-contents) "refreshed")'
```

Show the latest available version and requirements for all three, so you can
prove the floor is satisfied before installing:

```bash
timeout 15s emacsclient -s "$SOCK" --eval \
  '(mapcar (lambda (p)
     (let ((d (cadr (assq p package-archive-contents))))
       (list p (package-desc-version d)
             (mapcar (lambda (r) (list (car r) (package-version-join (cadr r))))
                     (package-desc-reqs d)))))
     (list (quote agent-shell) (quote acp) (quote shell-maker)))'
```

Read the new `agent-shell` reqs: its `shell-maker` floor must be met by the
`shell-maker` version you're about to install. If it isn't (MELPA lag), STOP and
tell the user — don't install a half-consistent set.

### 3. Install deps first, then agent-shell — one eval each, no prompts

Suppress interactive prompts for the duration so nothing blocks the user's
minibuffer, and wrap each install in `condition-case`:

```bash
for P in acp shell-maker agent-shell; do
  timeout 90s emacsclient -s "$SOCK" --eval \
    "(condition-case e
         (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t))
                   ((symbol-function 'yes-or-no-p) (lambda (&rest _) t)))
           (package-install (cadr (assq '$P package-archive-contents)))
           \"$P OK\")
       (error (format \"$P ERR: %S\" e)))"
done
```

Each call should return `"<pkg> OK"`. If one returns `ERR:` or the loop is
interrupted, re-run that single package's eval before moving on — do not
proceed to `agent-shell` until both deps report OK.

### 4. Verify on disk

```bash
ls -dt ~/.emacs.d/elpa/agent-shell-2* ~/.emacs.d/elpa/acp-2* \
       ~/.emacs.d/elpa/shell-maker-2* 2>/dev/null | head
cat ~/.emacs.d/elpa/agent-shell-<newest>/*-pkg.el   # confirm reqs vs installed
```

Confirm the newest `agent-shell` dir's `shell-maker` floor is satisfied by the
newest `shell-maker` dir.

### 5. Tell the user to restart

The install writes new dirs to disk, but the **running Emacs still has the old
versions loaded in memory** — `package.el` only picks the newest dir on a fresh
startup. Report the before → after version table and explicitly say a **restart
of Emacs is required** for the update to take effect. Offer to check which
versions are actually loaded now (`package-alist` / `(assq 'agent-shell
package-alist)`) to confirm whether a restart has happened.

## Report format

Give a compact before → after table:

```
package      was              →  now (installed)
agent-shell  <old>            →  <new>
shell-maker  <old>            →  <new>   (satisfies agent-shell's floor)
acp          <old>            →  <new>
```

Then the restart reminder. Offer (don't auto-run) `package-autoremove` to prune
stale dirs.
