---
name: clean-task-workspaces
description: Delete the local branches of the current repository whose GitHub PR is merged, with their worktrees and origin branches, then fast-forward the default branch
disable-model-invocation: true
allowed-tools: Bash(git:*), Bash(gh pr list:*)
---

Run every git command with `git -C <main>`, where `<main>` is the main checkout: the first
`worktree` line of `git worktree list --porcelain`. `<current>` is the output of
`git rev-parse --show-toplevel` in the directory the skill starts in. `<default>` is the
output of `git symbolic-ref refs/remotes/origin/HEAD` without the `refs/remotes/origin/`
prefix, read after step 1.

# 1. Fetch

1. `git fetch --prune origin`.
2. `git remote set-head origin --auto`. This sets `refs/remotes/origin/HEAD` to the remote's
   current default branch.

# 2. Find merged branches

1. List the local branches other than `<default>`:
   `git for-each-ref --format='%(refname)' refs/heads/`, with the `refs/heads/` prefix
   removed from each line.
2. For each branch, run
   `gh pr list --state merged --head <branch> --json number,headRefName,headRefOid,isCrossRepository`.
   `--head` matches the branch name in any repository. Drop the results where
   `isCrossRepository` is `true`. Keep the branches with at least one remaining result.
3. Keep a branch only when its tip is an ancestor of the head of one of its PRs:
   `git merge-base --is-ancestor refs/heads/<branch> <headRefOid>`. Exit 0 means ancestor,
   exit 1 means not an ancestor, any other exit is an error. On an error, run
   `git fetch origin refs/pull/<number>/head` and check again. `<headRefOid>` in step 3 is
   the head of the PR that passes this check.
4. Record each branch dropped in 2.2 or 2.3 with its reason: no merged PR, commits after the
   PR head, or git's error message from a repeated error.

# 3. Delete

For each branch from step 2:
1. Find its worktree in `git worktree list --porcelain`. If the worktree is `<current>`, keep
   the branch.
2. If it has a worktree:
   1. If `git -C <path> ls-files -v` lists an entry whose tag is not `H`, keep the branch.
      The tags `S`, `s` and `h` mark skip-worktree or assume-unchanged entries. The skill does
      not support them.
   2. List the ignored entries:
      `git -C <path> ls-files --others --ignored --exclude-standard --directory`.
   3. Compare each entry with the same path in `<main>`:
      `git diff --no-index --quiet <main>/<entry> <path>/<entry>`. Exit 0 means identical.
      Any other exit is a mismatch, including an entry missing from `<main>`.
   4. If any entry mismatches, show the mismatched entries and ask the user whether to remove
      the worktree. On no, keep the branch.
   5. `git worktree remove <path>`. git refuses dirty and locked worktrees. On a refusal,
      keep the branch.
3. Record the branch tip SHA.
4. If `refs/remotes/origin/<branch>` exists:
   1. Read `<origin sha>` once: `git rev-parse refs/remotes/origin/<branch>`.
   2. Keep the branch unless `git merge-base --is-ancestor <origin sha> <headRefOid>`
      succeeds.
   3. `git push --force-with-lease=<branch>:<origin sha> origin --delete <branch>`. On a
      refusal, keep the branch.
5. `git branch -D <branch>`.

Do not pass `--force` or `-f` to any command. `--force-with-lease` is used only in step 3.4.

# 4. Fast-forward

If `git -C <main> branch --show-current` is `<default>`, run
`git -C <main> merge --ff-only refs/remotes/origin/<default>`.

# 5. Report

- **Deleted**: branch, worktree, origin branch and tip SHA. `git branch <branch> <sha>`
  restores a branch until garbage collection removes its commits.
- **Kept**: each local branch left in place, with its reason: no merged PR, commits after
  the PR head, current worktree, skip-worktree or assume-unchanged entries, mismatched
  ignored entries the user chose to keep, origin branch with commits after the PR head, or
  git's error message.
- **Fast-forward**: the result of step 4.
- **Remaining**: `git branch -vv` and `git worktree list`.
- When `<current>` is kept, the command to clean it later:
  `cd <main> && claude "/clean-task-workspaces"`.
