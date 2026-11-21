# dotemacs

Dan's personal Emacs config, checked out at `~/opt/dotemacs` and linked as
`~/.emacs.d`. These rules override the global git defaults for this repo.

## Git

- Commit directly to `emacs`, the default branch. No Linear tickets, no `dg/`
  branches, no worktrees unless asked.
- Before starting new changes, commit any uncommitted work already in the tree,
  one commit per topic. Runtime state files written by packages go in
  `.gitignore`, not in a commit.

## Layout

- `init.el` loads every `packages/*.el` file in name order. New config goes in
  the matching `packages/dg-<topic>.el`.
- `elpa/` is untracked installed packages. Read it for upstream source, never
  edit it.

## Running Emacs

The live Emacs session loads from this checkout. After editing, apply the change
by evaluating it through `emacsclient` (always with `timeout`) instead of asking
for a restart.
