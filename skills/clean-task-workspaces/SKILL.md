---
name: clean-task-workspaces
description: Delete the local branches of the current repository whose GitHub PR is merged, with their worktrees and origin branches, then fast-forward the default branch
disable-model-invocation: true
allowed-tools: Bash(git:*), Bash(gh pr list:*)
---

Run every git command with `git -C <main>`, where `<main>` is the main checkout: the first
`worktree` line of `git worktree list --porcelain`. `<current>` is the output of
`git rev-parse --show-toplevel` in the directory the skill starts in.

# 1. Fetch

`git fetch --prune origin`.

# 2. Find merged branches

1. `gh pr list --state merged --limit 500 --json headRefName,headRefOid`.
2. Keep the PRs whose `headRefName` is a local branch: `git rev-parse -q --verify refs/heads/<branch>`.
3. Keep a branch only when its tip is an ancestor of the PR's head:
   `git merge-base --is-ancestor refs/heads/<branch> <headRefOid>`. A branch with commits
   after the PR head is kept.

# 3. Delete

For each branch from step 2:
1. Find its worktree in `git worktree list --porcelain`. If the worktree is `<current>`, keep
   the branch.
2. If it has a worktree, run `git worktree remove <path>`. git refuses dirty and locked
   worktrees. On a refusal, keep the branch.
3. `git branch -D <branch>`. Record its tip SHA first.
4. If `refs/remotes/origin/<branch>` exists, run `git push origin --delete <branch>`.

Do not pass `--force` to any command.

# 4. Fast-forward

`<default>` is `git symbolic-ref --short refs/remotes/origin/HEAD` without `origin/`. If
`git -C <main> branch --show-current` is `<default>`, run
`git -C <main> merge --ff-only origin/<default>`.

# 5. Report

- **Deleted**: branch, worktree, origin branch and tip SHA. `git branch <branch> <sha>`
  restores a branch until garbage collection removes its commits.
- **Kept**: each branch from step 2 left in place, with the reason or git's error message.
- **Fast-forward**: the result of step 4.
- **Remaining**: `git branch -vv` and `git worktree list`.
- When `<current>` is kept, the command to clean it later:
  `cd <main> && claude "/clean-task-workspaces"`.
