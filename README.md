# skills

Agent skills for repository setup and git workflow.

| Skill | Purpose |
|---|---|
| [`setup-repo`](skills/setup-repo/README.md) | Sets up or syncs CI and development tools in a GitHub repository, with Python projects on uv or podman: pre-commit, Ruff, pytest, pyright, gitleaks, zizmor, Dependabot, branch protection, OpenSpec, CodeRabbit, license. Invoked with `/setup-repo` only. |
| `commit-properly` | Commits the changes on the current branch as tested, coherent commits with conventional messages. |
| `setup-task-workspace` | Creates a git worktree and branch for a Linear or GitHub issue or a plain task summary. |
| `clean-task-workspaces` | Deletes the local branches whose GitHub PR is merged, with their worktrees and origin branches, then fast-forwards the default branch. Invoked with `/clean-task-workspaces` only. |
| `open-issue` | Files a bug or task found in the current session as a GitHub issue. |
| `explore-names` | Explores and selects names for a project, repository or skill in scored rounds that mix exploitation of liked names with exploration of new directions. |

## Install

With the [skills CLI](https://github.com/vercel-labs/skills), for all projects:

```
npx skills add csggnn/skills -g --skill '*'
```

`-g` installs to `~/.agents/skills` and links each skill into the selected agents' skill folders. `--skill '*'` selects every skill in the repository. `-a <agent> -y` replaces the agent prompt, e.g. `-a claude-code -y`.

Update installed skills and install skills added to the repository since:

```
npx skills update -g --discover
```

From a clone, linked so that edits in the clone take effect:

```
git clone https://github.com/csggnn/skills ~/Projects/skills
mkdir -p ~/.agents/skills ~/.claude/skills
for s in ~/Projects/skills/skills/*/; do
    ln -s "$s" ~/.agents/skills/
    ln -s ~/.agents/skills/"$(basename "$s")" ~/.claude/skills/
done
```

Rerun the loop after a pull to link skills added since. Skills already linked report `File exists`.

## Layout

```
skills/<name>/SKILL.md   frontmatter name and description, then the instructions
skills/<name>/*          files the skill reads, e.g. setup-repo/templates/ci.yml
```

## Development

Requirements: [uv](https://docs.astral.sh/uv/), which runs pre-commit and its hooks.

One-time setup:

```
uvx pre-commit install
```

All local checks: `uvx pre-commit run --all-files`. Commit hooks run the same checks.

CI (`.github/workflows/ci.yml`) runs the `check` job on every pull request and on pushes to `main`: the pre-commit hooks on all files and a gitleaks scan of the checked-out commit. `main` accepts only pull requests that pass `check`.

Automation:
- Dependabot updates GitHub Actions and pre-commit hooks weekly. Minor and patch updates merge automatically after `check` passes.
- CodeRabbit reviews pull requests. A comment `@coderabbitai review` on a pull request triggers a review.

## License

MIT
