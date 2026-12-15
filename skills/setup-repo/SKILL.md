---
name: setup-repo
description: Set up or sync CI and dev tooling in a GitHub repository, with support for Python projects on uv or podman
argument-hint: "[repo-path, default: cwd]"
disable-model-invocation: true
---
Set up CI and development tools in the target repository. The target is `$ARGUMENTS` or the
current directory.

## Principles

- `.pre-commit-config.yaml` defines every check that reads files as text: hygiene, Ruff,
  shellcheck, gitleaks, zizmor. Local commits and CI run the same file.
- Checks that need the project's installed dependencies run in the project environment:
  `uv run` for a uv project, the podman image for a podman project. Tests and the app run
  the code. The type checker reads the code and resolves its imports against the installed
  packages. pre-commit runs none of them.
- Every version is pinned and Dependabot updates it: GitHub Actions by commit hash, pre-commit
  hooks by `rev`, packages by lockfile, OpenSpec by `package.json`.
- Every update reaches the default branch through a pull request that passes the required CI
  checks.
- `templates/` in this skill's folder holds the standard files. Every repo gets the same
  files. A repo-specific deviation from a template carries a comment that starts with
  `# exception:` and states its reason.
- uv and pre-commit run at their latest release. The hooks and lockfiles they run are pinned.

## Layers

| Layer | Applies to | Adds |
|---|---|---|
| Base | every repo | pre-commit (hygiene hooks, gitleaks, shellcheck, zizmor), CI `check` job, actions pinned by hash, Dependabot, branch protection, auto-merge, head-branch deletion on merge, secret scanning, `.editorconfig`, `.gitignore`, license, docs, CLAUDE.md; optional CodeRabbit, OpenSpec, simplicity-rules |
| Python | repos with Python code | Ruff, pytest, pyright (uv project) |
| podman | Python repos whose tests run in a container | a CI job that builds the image with podman and runs the tests in it |

A Python repo runs its code in one environment:
- **uv project**: `uv.lock`, `[tool.uv]` or the `uv_build` backend in `pyproject.toml`.
- **podman project**: a `Containerfile` or `Dockerfile`, and a statement in the docs or CI
  that the tests run in the container.

## Templates

| File | Repo path |
|---|---|
| `templates/ci.yml` | `.github/workflows/ci.yml` |
| `templates/pre-commit-config.yaml` | `.pre-commit-config.yaml` |
| `templates/dependabot.yml` | `.github/dependabot.yml` |
| `templates/dependabot-automerge.yml` | `.github/workflows/dependabot-automerge.yml` |
| `templates/openspec-regenerate.yml` | `.github/workflows/openspec-regenerate.yml` |
| `templates/openspec-rules.yaml` | `rules:` block of `openspec/config.yaml` |
| `templates/coderabbit.yaml` | `.coderabbit.yaml` |
| `templates/editorconfig` | `.editorconfig` |
| `templates/claude-md.md` | `## Development` section of `CLAUDE.md` |

Placeholders, filled when a file is written:
- `PIN`: `<commit sha> # <tag>` of the action's latest release.
- `LATEST`: any tag, then `uvx pre-commit autoupdate` sets the latest.
- `DEFAULT_BRANCH`, `TEST_COMMAND`, `ECOSYSTEM`: from the detected facts.

A `# block: <tool>` ... `# end block` section, or `<!-- block: <tool> -->` ...
`<!-- end block -->` in Markdown, is written only when that tool applies. The marker lines
are not written.

## Mode

- **Sync** when the repo has `.pre-commit-config.yaml` and `.github/workflows/ci.yml`
  with a `check` job. Run [Sync](#sync).
- **Setup** otherwise. Run steps 1 to 5.

## 1. Detect

Collect these facts. Do not modify anything in this step.

- Git state: `git rev-parse --show-toplevel`, `git remote -v`, current branch.
- GitHub remote: `gh repo view --json nameWithOwner,visibility,defaultBranchRef`.
  No git repo or no GitHub remote: stop and state that the skill requires a GitHub
  repository.
- Python: `pyproject.toml`, `setup.py` or `*.py` files.
- Shell: `*.sh` files.
- Python environment, as defined in [Layers](#layers): uv project (run `uv lock` when
  `uv.lock` is missing) or podman project. A Python repo that is neither: stop, and list the
  migration to a uv project for the user to do before running the skill again:
  - `pyproject.toml`, e.g. `uv init --bare`.
  - Runtime dependencies: `uv add -r requirements.txt`. Dev dependencies, e.g.
    `requirements-dev.txt`: `uv add --dev -r <file>`.
  - Tests that import the code: an installed package (a `[build-system]` in
    `pyproject.toml`) or `pythonpath` in `[tool.pytest.ini_options]`.
  - `uv run pytest` passes. The `requirements*.txt` files are deleted.
- Container files of a podman project: each `Containerfile` and `Dockerfile` and the folders
  that hold them, and the compose file (`compose.yml`, `compose.yaml`, `docker-compose.yml`)
  with the service that runs the tests.
- Test command: from CI workflows, `README*`, `CLAUDE.md`, `pyproject.toml`.
- Code expected: true unless the repo holds only docs, data or config, or the user said so.
- New repo: no code files and no language manifest. Step 2 asks whether it is a Python
  project.
- Existing setup: `.github/workflows/` (and each `uses:` that is not a 40-character commit
  hash), `.pre-commit-config.yaml`, `git config core.hooksPath` and its folder, scripts that
  wrap a linter (e.g. `scripts/ruff.sh`), `.claude/settings*.json` hooks and scripts that
  call such a script or run a pre-commit hook by id (e.g. `pre-commit run ruff-check`),
  `.coderabbit.yaml`, `openspec/`, `package.json`, `[tool.ruff]` or `ruff.toml`,
  `.editorconfig`, `.gitignore`, `.github/dependabot.yml`, `CLAUDE.md` and its
  `setup-repo:start` block, `LICENSE*`,
  `COPYING*`, the `license` field in `pyproject.toml` or `package.json`.
- GitHub settings: `gh api repos/{owner}/{repo} -q '{auto_merge: .allow_auto_merge, merge_commit: .allow_merge_commit, delete_branch: .delete_branch_on_merge, security: .security_and_analysis}'`
  and `gh api repos/{owner}/{repo}/branches/{default}/protection` (404: none; 403: needs a
  public repo or GitHub Pro). Dependabot alerts: `gh api repos/{owner}/{repo}/vulnerability-alerts`
  (204: on; 404: off). Dependabot security updates:
  `gh api repos/{owner}/{repo}/automated-security-fixes -q .enabled`.

Print a short table of the findings.

## Sync

Brings a repo set up earlier to the current templates.

1. Run step 1.
2. Compare each template whose layer applies with its repo file. Ignore versions:
   Dependabot owns them.
   - A tool set up without a question in step 2, whose condition applies and which the
     repo lacks by the last column of its table: set it up as in step 3. When it is set up
     and some of its template files are missing, add them.
   - Missing files of an optional tool: ask once per tool, with no option pre-selected. An
     optional tool with none of its files in the repo is offered as the whole tool; the
     user can have declined it earlier. An optional tool with some of its files present is
     offered its missing files.
   - Repo file present, content in the template and missing from the repo: add it.
   - Repo file present, content in the repo and missing from the template, with an
     `# exception:` comment: keep it.
   - Repo file present, content in the repo and missing from the template, without an
     `# exception:` comment: ask whether to remove it or keep it with an `# exception:`
     comment.
   - `CLAUDE.md` with a `setup-repo:start` block: replace the text between
     `<!-- setup-repo:start` and `<!-- setup-repo:end -->` with the block of
     `templates/claude-md.md`. The rest of the file belongs to the project and stays
     unchanged. No block, or no `CLAUDE.md`: write it as in [CLAUDE.md](#claudemd).
3. Add missing Dependabot ecosystems of the tools present, and the GitHub settings of
   step 4 that are not set.
4. Update the callers of hooks whose id or stage changed in the template, found in step 1.
   A call to `ruff-check` or `ruff-format` by id runs the report-only hooks and fixes
   nothing. Replace it with the `ruff-fix`, `ruff-format-fix` and `ruff-lint` runs of the
   [pre-commit](#pre-commit) section.
5. Update the docs as in [Documentation](#documentation).
6. Publish as in step 4, one commit per tool, and report as in step 5.
7. When this sync added `dependabot-automerge.yml`: after the merge to the default branch,
   comment `@dependabot rebase` on each open Dependabot pull request. The workflow runs on
   a pull request only when it opens or receives a push, so pull requests opened before
   the workflow existed have no auto-merge until then.
8. List the open Dependabot pull requests that auto-merge leaves to the user:
   `gh pr list --author app/dependabot --state open --json number,title,url,autoMergeRequest`,
   the entries with `autoMergeRequest` null.

## 2. Ask

These tools are set up without a question, when their layer and condition apply and they
are not already set up:

| Tool | Condition | Set up when the repo has |
|---|---|---|
| pre-commit (hygiene hooks, gitleaks) | always | `.pre-commit-config.yaml` |
| shellcheck | always | the `shellcheck` hook |
| Ruff (lint + format) | Python | the `ruff-pre-commit` hooks |
| Type checker (pyright) | uv project | `uv run pyright` in CI |
| pytest scaffold | uv project and no tests directory | a tests directory |
| GitHub Actions CI workflow | always | `.github/workflows/ci.yml` |
| zizmor and actions pinned by hash | always | the `zizmor` hook |
| Dependabot | always | `.github/dependabot.yml` |
| Branch protection requiring CI | public repo, or private repo on GitHub Pro | protection on the default branch |
| `.editorconfig` + `.gitignore` | missing | the file |
| GitHub secret scanning + push protection | public repo | both settings enabled |
| `## Development` section of CLAUDE.md | always | a `setup-repo:start` block in `CLAUDE.md` |

Ask with AskUserQuestion, in this order:

1. For a new repo with code expected, single-select "Project type":
   - Python (Recommended): a uv package created by `uv init --package`. The repo is a uv
     project for the rest of the setup.
   - No Python: base layer only.
2. Multi-select "Optional tools", listing the tools above in the question text. Hide the
   tools already set up. Skip the question when none remain.
   - CodeRabbit (Recommended).
   - simplicity-rules plugin (Recommended).
   - OpenSpec.
3. When no license file exists, single-select "License", with the repo visibility and the
   copyright holder and year of [License](#license) in the question text:
   - MIT (Recommended): permissive open source license.
   - Proprietary, all rights reserved: closed license. No use, copy, modification or
     distribution without written permission from the copyright holder.
   - No license file.

## 3. Apply

Apply the tools of step 2 in this order. This step writes files and settings and runs no checks:
[Publish](#4-publish) runs them once every file exists. Read each existing file before
changing it. Merge into
existing config instead of overwriting it. Resolve current versions at run time; do not use
versions from memory:
- pre-commit hooks: `uvx pre-commit autoupdate`.
- A GitHub Action: latest tag `gh release view -R <owner>/<action> --json tagName -q .tagName`,
  its commit `gh api repos/<owner>/<action>/commits/<tag> -q .sha`.
- PyPI and npm packages: `uv add`, `npm install`, `npm view <package> version`.

### New Python project
- `uv init --package --author-from none`. It creates `pyproject.toml` without an
  `authors` field, `src/<name>/__init__.py` and `.python-version`.
- `uv lock`.

### Python version (uv project)
- `.python-version` pins the Python minor version for uv, locally and in CI. A repo without
  it: `uv python pin <version>` with the minor version of the project's `.venv`
  (`uv run python -V`).

### Ruff (Python)
- Configuration in `pyproject.toml`, or `ruff.toml` when the repo has no `pyproject.toml`.
  Keep an existing configuration. A new one:
  ```toml
  [tool.ruff]
  line-length = 100

  [tool.ruff.lint]
  select = ["E", "F", "W", "I", "B", "UP", "SIM", "C90", "RUF"]

  [tool.ruff.lint.mccabe]
  max-complexity = 10
  ```
- Ruff runs from the `ruff-pre-commit` hooks. Do not add it as a project dependency.
- Commit hooks report findings and leave files unchanged. Fixes run from the manual stage:
  `uvx pre-commit run ruff-fix --hook-stage manual --all-files`, then
  `uvx pre-commit run ruff-format-fix --hook-stage manual --all-files`. [Publish](#4-publish)
  runs them.

### Type checker (uv project)
- `[tool.pyright]` in `pyproject.toml` with `typeCheckingMode = "standard"`.
- `uv add --dev pyright` and a CI step `uv run pyright`.

### pytest (uv project)
- `uv add --dev pytest`. Create `tests/test_smoke.py` importing the package, e.g. the
  `src/<name>` package of a new Python project. pytest exits with code 5 when it collects no
  tests, so the smoke test keeps CI passing before the first real test exists.

### pre-commit
- `templates/pre-commit-config.yaml`, with the Ruff block for a Python repo and the
  `uv project` block for a uv project. Its `uv-lock` hook updates
  `uv.lock` when `pyproject.toml` changes.
- Repo-specific steps that need a project tool, e.g. a diagram render that runs a container,
  are `repo: local` hooks with `language: system` and an `# exception:` comment.
- Replace an existing custom hook setup:
  - Port each step of the `core.hooksPath` hook to a pre-commit hook. Then delete the hook
    folder and run `git config --unset core.hooksPath`. `pre-commit install` refuses to run
    while `core.hooksPath` is set.
  - Replace calls to a linter wrapper script with the pre-commit hook, e.g. a Claude Code
    hook runs `uvx pre-commit run ruff-fix --hook-stage manual --files "$file"`,
    `uvx pre-commit run ruff-format-fix --hook-stage manual --files "$file"` and
    `uvx pre-commit run ruff-lint --files "$file"`. The fix runs exit 1 when they modify the
    file or when findings remain, so the hook ignores their exit status. The exit status of
    `ruff-lint` reports remaining findings. Delete the wrapper when nothing calls it.
- The `gitleaks` hook scans staged changes on each local commit. In CI it has no staged
  changes and passes without a scan.
- The `gitleaks-committed` hook, in the `manual` stage, scans committed content with
  `gitleaks git`. The CI `check` job runs it on the checked-out commit. Locally it scans the
  full history. GitHub push protection is a second server-side check in a public repo.
- Run `uvx pre-commit autoupdate` and `uvx pre-commit install`.

### GitHub Actions CI
- `templates/ci.yml`. The `uv project` block for a uv project, with `TEST_COMMAND` such as
  `uv run pytest`, and the type checker step.
- A podman project runs its tests in a second job, described in [podman](#podman). Replace a
  lint workflow that duplicates a pre-commit hook with the `check` job.
- Every job has `timeout-minutes: 30`. The GitHub default is 6 hours, so a hung test would
  use 6 hours of the Actions minutes of a private repo.
- A hook that cannot run in CI is listed in `env: SKIP:` of the pre-commit step, with an
  `# exception:` comment.
- Pin every `uses:` in every workflow to a commit hash with the tag as a comment:
  `uses: actions/checkout@<sha> # v7.0.1`. A major-version tag such as `@v4` is pinned to
  the commit of the latest release; run CI before merging that upgrade.

### podman (podman project)
- A second job of `ci.yml`, with an `# exception:` comment and `timeout-minutes: 30`: check
  out the code with `persist-credentials: false`, build the image with `podman build`, and
  run `TEST_COMMAND` in it with `podman run`, the checkout bind-mounted as the working
  directory.
- The CI job builds and runs the image without the compose file. A compose file holds local
  mounts, such as API key folders under `$HOME`, that CI does not have.
- Dependabot: the `docker` entry with `directories:` listing each folder that holds a
  `Containerfile` or `Dockerfile`, and the `pip` entry when the image installs from
  `requirements*.txt`.

### Dependabot
- `templates/dependabot.yml`, one entry per ecosystem present. These version updates run
  weekly with a 7-day cooldown.
- Dependabot alerts and security updates, set in [GitHub settings](#github-settings-outward-facing-one-confirmation).
  A security update opens a pull request when a vulnerability in a dependency is published.
- `templates/dependabot-automerge.yml`. On each push to a Dependabot pull request it enables
  auto-merge for a minor or patch update and disables it for any other update or failed
  metadata. A failed lookup of the current auto-merge state fails the run and leaves
  auto-merge unchanged. It is the only workflow that sets auto-merge.
- Auto-merge needs "Allow auto-merge"
  (`gh api -X PATCH repos/{owner}/{repo} -F allow_auto_merge=true`) and branch protection
  that requires the CI checks. Without a required check, auto-merge merges before CI runs.
  Without branch protection, skip the workflow and state that Dependabot pull requests need a manual merge.

### CodeRabbit
- `templates/coderabbit.yaml`.
- CodeRabbit skips automatic reviews in repositories with fewer than 10 stars. A comment
  `@coderabbitai review` on the pull request triggers a review. The Documentation section
  states this command when CodeRabbit is selected.
- Check installation: `gh api repos/{owner}/{repo}/installation` fails without app admin
  rights, so ask the user instead. If the app is not installed, give the link
  `https://github.com/apps/coderabbitai/installations/new` and state that selecting
  "All repositories" covers repos created later.

### OpenSpec
OpenSpec is a pinned dev dependency. Dependabot bumps it and CI regenerates its files.

- Pin the CLI: `npm install --save-dev --save-exact --ignore-scripts @fission-ai/openspec@latest`.
  Set `"private": true` in `package.json`. Commit `package.json` and `package-lock.json`.
  Add `node_modules/` to `.gitignore`.
- `npx openspec init --tools claude --no-animation` in the repo root.
- Merge the `rules:` block of `templates/openspec-rules.yaml` into
  `openspec/config.yaml`. Repo-specific rules go after the shared rules of the same artifact.
- The `.claude/skills/openspec-*` files are generated. Do not edit them.
- The `OpenSpec` block of `templates/ci.yml`.
- Dependabot: the `npm` entry.
- `templates/openspec-regenerate.yml`. It regenerates the files on a Dependabot bump and
  approves the CI runs of its commit. `dependabot-automerge.yml` sets auto-merge.
- When the approval step in the workflow fails, the Dependabot pull request stays open with
  CI runs awaiting approval. Approve them once in the Actions tab. After that merge, the
  bot's commit is on the default branch and later runs need no approval.
- Local runs use `~/.local/bin/openspec`, which runs the version pinned in the enclosing
  repo's `package.json` through `npx`.

### simplicity-rules plugin
- If `claude plugin marketplace list` lacks it: `claude plugin marketplace add csggnn/simplicity-rules`.
- `claude plugin install simplicity-rules@simplicity-rules --scope local`. It enables the
  plugin for this repo on this machine, in `.claude/settings.local.json`. The default scope,
  `user`, enables it in every project.
- Run the plugin's `scripts/check-versions.sh` and report mismatches.
- Requires uv. Install uv first if missing, after asking.

### Hygiene files
- `templates/editorconfig` as `.editorconfig`.
- `.gitignore`: Python template entries for a Python repo, plus `.env`, `.venv/`,
  `.claude/settings.local.json`.

### License
- Copyright holder: `git config user.name`, confirmed with the user. Year: current year.
- MIT: write `LICENSE` with the standard MIT text from https://opensource.org/license/mit.
  Set `license = "MIT"` in `pyproject.toml` and `"license": "MIT"` in `package.json`.
- Proprietary: write `LICENSE`:
  ```
  Copyright (c) <year> <holder>. All rights reserved.

  This software and its source code are proprietary and confidential. No part of it may
  be used, copied, modified, merged, published, distributed, sublicensed or sold without
  prior written permission from the copyright holder.
  ```
  Set `license = "LicenseRef-Proprietary"` in `pyproject.toml`. In `package.json` set
  `"license": "UNLICENSED"` and `"private": true`.
- If the repo is public on GitHub and the user picks Proprietary, state that the code is
  still visible to anyone and ask whether to keep it public.
- Update an existing License section in `README.md`. Add a one-line `## License` section
  when the README has none.

### Documentation
Runs after all tools are applied and before CLAUDE.md.
- Read the repo docs: `README*`, `CONTRIBUTING*`, `docs/`, `DEVELOPMENT*`, `HACKING*`,
  `CLAUDE.md`, `AGENTS.md`.
- Pick one target, first match wins:
  1. An existing section on development, contributing, testing or CI, in any of these files.
  2. `CONTRIBUTING.md` or a development page under `docs/`.
  3. A new `## Development` section at the end of `README.md`.
  4. A new `README.md` with the repo name and that section.
- Write a short section, at most about 20 lines:
  - Development requirements, one line each: uv (pre-commit and its hooks), Node.js
    (OpenSpec), podman for a podman project. A user who only runs
    the project does not need them; keep the user setup separate.
  - One-time setup commands, e.g. `uvx pre-commit install`, `uv sync`,
    `npm ci --ignore-scripts`.
  - Command that runs all local checks, e.g. `uvx pre-commit run --all-files`.
  - Command that runs the tests in the container, for a podman project: through the compose
    service when the repo has a compose file, e.g. `podman-compose exec <service> <test
    command>`, otherwise the `podman build` and `podman run` commands of the CI job.
  - Commands that apply Ruff fixes and formatting, for a Python repo: the `ruff-fix` and
    `ruff-format-fix` runs from the Ruff section.
  - What CI runs and on which events, and the required checks.
  - Other automation in use, one line each: Dependabot, CodeRabbit with its
    `@coderabbitai review` trigger, OpenSpec, simplicity-rules.
- Match the target file's heading levels, tone and formatting. Reuse the commands from the
  config files; do not invent commands.
- Describe only tools that are present after this run. If the target already describes CI,
  hooks or lint commands, update that text instead of adding a second description. Remove
  text about deleted hooks and scripts.
- In `AGENTS.md`, when present and not the target, add the local check command if it is
  missing.

### CLAUDE.md
- `templates/claude-md.md` as the `## Development` section of `CLAUDE.md`. No `CLAUDE.md`:
  create it with this section only. A `CLAUDE.md` without the section: append it. Lines
  elsewhere in `CLAUDE.md` that state the same commands or rules as the section: show them
  and ask once whether to remove them. Remove them when the user agrees; keep the rest of
  the file.
- The lines between `<!-- setup-repo:start` and `<!-- setup-repo:end -->` belong to the
  skill. [Sync](#sync) rewrites them.
- Below the end marker, write the lines that belong to the project, once:
  - Tests and types: `TEST_COMMAND` and, for a uv project, `uv run pyright`. For a podman
    project, the command that runs the tests in the container, from the
    [Documentation](#documentation) section.
  - `When commands, hooks or CI change, update the lines above this one and the Development
    docs.`
- Claude Code reads `CLAUDE.md` at the start of each session in the repo.

## 4. Publish

- Stage every file: `git add -A`. pre-commit checks only the files git tracks, and
  `.gitignore` keeps caches and `.venv/` out.
- With Ruff, run the `ruff-fix` and `ruff-format-fix` runs of the [Ruff](#ruff-python)
  section on all files, then `git add -A`.
- Run `uvx pre-commit run --all-files`, the tests and the type checker. Fix failures in the
  files this run wrote. Report findings in existing code; do not hand-fix them unless asked.
- Commit with the `commit-properly` skill, one commit per tool, on a branch.
- Push the branch and open a pull request. Wait for CI. Fix failures in the same branch.

### GitHub settings (outward-facing, one confirmation)
After the CI jobs have run once, list the settings below that are not set yet, each with
what it changes, and ask one confirmation for all of them. Apply them after the
confirmation. When the user declines, apply none, list them as manual steps, and state that
Dependabot pull requests need a manual merge.

- Secret scanning and push protection:
  `gh api -X PATCH repos/{owner}/{repo} -f security_and_analysis[secret_scanning][status]=enabled -f security_and_analysis[secret_scanning_push_protection][status]=enabled`.
- Branch protection. The CI jobs have run once, so their check names exist. Require
  each CI job that runs on every pull request, pull requests before merge, and the same
  rules for administrators:
  ```
  gh api -X PUT repos/{owner}/{repo}/branches/{default}/protection --input - <<'EOF'
  {"required_status_checks": {"strict": false, "contexts": ["check"]},
   "enforce_admins": true,
   "required_pull_request_reviews": {"required_approving_review_count": 0},
   "restrictions": null}
  EOF
  ```
  A job limited by `paths:` cannot be required: a pull request that skips it never merges.
- Allow auto-merge.
- Allow merge commits, when `allow_merge_commit` is false:
  `gh api -X PATCH repos/{owner}/{repo} -F allow_merge_commit=true`.
  `dependabot-automerge.yml` merges with `gh pr merge --merge`, and `openspec-regenerate.yml`
  relies on the merge commit. The confirmation states that the setting also changes the
  merge options of every other pull request.
- Automatically delete head branches, when `delete_branch_on_merge` is false:
  `gh api -X PATCH repos/{owner}/{repo} -F delete_branch_on_merge=true`. GitHub deletes the
  branch of each merged pull request, Dependabot branches included.
- Dependabot alerts and security updates:
  `gh api -X PUT repos/{owner}/{repo}/vulnerability-alerts`, then
  `gh api -X PUT repos/{owner}/{repo}/automated-security-fixes`.

## 5. Report

- Print a table: tool, status (added / present / skipped / failed), files touched.
- Name the doc file and section that holds the CI description.
- List manual steps left to the user (CodeRabbit app install, secrets, first Dependabot
  approval).
