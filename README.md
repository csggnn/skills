# skills

Agent skills for repository setup and git workflow.

| Skill | Purpose |
|---|---|
| [`setup-repo`](skills/setup-repo/README.md) | Sets up or syncs CI and development tools in a GitHub repository, with Python projects on uv or podman: pre-commit, Ruff, pytest, pyright, gitleaks, zizmor, Dependabot, branch protection, OpenSpec, CodeRabbit, license. Invoked with `/setup-repo` only. |
| `commit-properly` | Commits the changes on the current branch as tested, coherent commits with conventional messages. |
| `start-task` | Creates a git worktree and branch for a Linear or GitHub issue. |
| `clean-task-workspaces` | Deletes the merged branches and worktrees of the current repository and their origin branches. Asks before each one that holds unmerged or uncommitted work. Invoked with `/clean-task-workspaces` only. |
| `open-issue` | Files a bug or task found in the current session as a GitHub issue. |
| `explore-names` | Explores and selects names for a project, repository or skill in scored rounds that mix exploitation of liked names with exploration of new directions. |

## Install

With the [skills CLI](https://github.com/vercel-labs/skills):

```
npx skills add csggnn/skills
```

From a clone, linked so that edits in the clone take effect:

```
git clone https://github.com/csggnn/skills ~/Projects/skills
for s in ~/Projects/skills/skills/*/; do
    ln -s "$s" ~/.agents/skills/
    ln -s ~/.agents/skills/"$(basename "$s")" ~/.claude/skills/
done
```

## Layout

```
skills/<name>/SKILL.md   frontmatter name and description, then the instructions
skills/<name>/scripts/   scripts the skill runs
skills/<name>/tests/     bats tests of the scripts
skills/<name>/*          files the skill reads, e.g. setup-repo/templates/ci.yml
```

## Development

Requirements: [uv](https://docs.astral.sh/uv/), which runs pre-commit and its hooks.

One-time setup:

```
uvx pre-commit install
```

All local checks: `uvx pre-commit run --all-files`. Commit hooks run the same checks.

The `bats` hook runs every `skills/*/tests/*.bats` file. pre-commit installs bats into a Node
environment. It uses the system Node when present and downloads Node otherwise. The tests need
`git` and `jq`.

CI (`.github/workflows/ci.yml`) runs the `check` job on every pull request and on pushes to `main`: the pre-commit hooks on all files and a gitleaks scan of the checked-out commit. `main` accepts only pull requests that pass `check`.

Automation:
- Dependabot updates GitHub Actions and pre-commit hooks weekly. Minor and patch updates merge automatically after `check` passes.
- CodeRabbit reviews pull requests. A comment `@coderabbitai review` on a pull request triggers a review.

## License

MIT
