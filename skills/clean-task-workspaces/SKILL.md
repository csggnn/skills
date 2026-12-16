---
name: clean-task-workspaces
description: Delete the merged branches and worktrees of the current repository, asking before each one that holds unmerged or uncommitted work
disable-model-invocation: true
allowed-tools: Bash("${CLAUDE_SKILL_DIR}/scripts/clean-task-workspaces.sh" *), AskUserQuestion
---

The script `"${CLAUDE_SKILL_DIR}/scripts/clean-task-workspaces.sh"` makes every git change.
Its header documents the subcommands, the output lines and the classes `safe`, `at-risk`
and `keep`.

# 1. Safe items

Run `clean-safe`. It deletes every `safe` item without asking, then fast-forwards the default
branch. It prints the remaining `at-risk` and `keep` items.

# 2. At-risk items

For each `at-risk` line, in order:
1. Run `show <branch>`.
2. Ask with AskUserQuestion. The question names the branch, its worktree and its origin
   branch, and states what deleting loses: the uncommitted files, the commits on no remote
   and the PR state from `show`. Options: **Delete**, **Keep**, **Keep all remaining**.
3. On **Delete**, run `remove <branch>`. On **Keep all remaining**, skip the rest.

The step is done when every `at-risk` item is deleted or kept.

# 3. Report

- **Deleted**: one row per `deleted` line with branch, worktree, origin branch and tip SHA.
  A branch is restored with `git branch <branch> <sha>` until garbage collection removes its
  commits. Uncommitted files of a removed worktree are not recoverable.
- **Kept**: each `keep` item and each `at-risk` item left in place, with its reason.
- The `fast-forward` line and every `note` line.
- When the current worktree is kept, the command to clean it later from the main checkout:
  `cd <main checkout> && claude "/clean-task-workspaces"`.
