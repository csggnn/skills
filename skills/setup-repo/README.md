# setup-repo

`setup-repo` sets up preconfigured tooling for a Python repository on GitHub, new or
existing: clean, healthy code, dependencies that stay up to date, security and
reproducibility. It makes opinionated choices of tools and configuration, favouring security,
reproducibility and minimal maintenance.

## Concerns

```mermaid
%%{init: {"flowchart": {"nodeSpacing": 20, "rankSpacing": 4}}}%%
flowchart LR
  %% Each column holds the same number of nodes, padded with hidden ones, so the columns align at the top.
  subgraph CH["<b>Code health</b>"]
    direction TB
    ch0["<i>Clean, typed,<br>testable code</i>"]:::goal ~~~ ch1("Ruff lint") ~~~ ch2("Ruff format") ~~~ ch3("pyright") ~~~ ch4("pytest smoke test") ~~~ ch5("File hygiene") ~~~ ch6("&nbsp;"):::hide
  end
  subgraph RE["<b>Reproducibility</b>"]
    direction TB
    re0["<i>Same environment<br>for anyone</i>"]:::goal ~~~ re1("uv.lock + uv-lock hook") ~~~ re2(".python-version") ~~~ re3("Pinned hook revisions") ~~~ re4("podman image"):::opt ~~~ re5("&nbsp;"):::hide ~~~ re6("&nbsp;"):::hide
  end
  subgraph SE["<b>Security</b>"]
    direction TB
    se0["<i>No leaked secrets,<br>no weak links</i>"]:::goal ~~~ se1("gitleaks") ~~~ se2("GitHub push protection") ~~~ se3("GitHub secret scanning") ~~~ se4("Security updates") ~~~ se5("zizmor + pinned Actions") ~~~ se6("ShellCheck")
  end
  subgraph ZU["<b>Zero upkeep</b>"]
    direction TB
    zu0["<i>The repo explains, updates<br>and maintains itself</i>"]:::goal ~~~ zu1("Docs + CLAUDE.md") ~~~ zu2("Dependabot") ~~~ zu3("Sync") ~~~ zu4("License") ~~~ zu5("&nbsp;"):::hide ~~~ zu6("&nbsp;"):::hide
  end
  subgraph AI["<b>AI workflow</b>"]
    direction TB
    ai0["<i>Steer and review<br>the agent's work</i>"]:::goal ~~~ ai1("OpenSpec"):::opt ~~~ ai2("simplicity-rules"):::opt ~~~ ai3("CodeRabbit"):::opt ~~~ ai4("&nbsp;"):::hide ~~~ ai5("&nbsp;"):::hide ~~~ ai6("&nbsp;"):::hide
  end
  CH ~~~ g1("&nbsp;"):::hide ~~~ RE ~~~ g2("&nbsp;"):::hide ~~~ SE ~~~ g3("&nbsp;"):::hide ~~~ ZU ~~~ g4("&nbsp;"):::hide ~~~ AI
  classDef goal fill:transparent,stroke:transparent
  classDef opt stroke:#8250df,stroke-width:2px,stroke-dasharray:5 3
  classDef hide fill:transparent,stroke:transparent
  classDef col fill:#8881,stroke:#8888
  class CH,RE,SE,ZU,AI col
```

Dashed outline: chosen per repository. The others are set up whenever they apply.

All of it is enforced by pre-commit locally, CI on every pull request, and branch protection;
see [Enforcement](#enforcement).

## Tools

| Tool | Concern | Role |
|---|---|---|
| [Ruff](https://docs.astral.sh/ruff/) | Code health | Lints and formats Python. Commit hooks report findings; fixes run on request. |
| [pyright](https://microsoft.github.io/pyright/) | Code health | Type checks a uv project in CI. |
| [pytest](https://docs.pytest.org/) | Code health | Runs the tests. A smoke test keeps CI green until the first real test exists. |
| [pre-commit-hooks](https://github.com/pre-commit/pre-commit-hooks), [EditorConfig](https://editorconfig.org/) | Code health | File hygiene: whitespace, final newline, valid YAML, TOML and JSON, no large files. |
| [uv](https://docs.astral.sh/uv/) | Reproducibility | Lockfile, pinned Python version, and the `uv-lock` hook that keeps `uv.lock` in step with `pyproject.toml`. |
| [podman](https://podman.io/) | Reproducibility | *Per repository.* Builds the image and runs the tests in it in CI. |
| [gitleaks](https://github.com/gitleaks/gitleaks) | Security | Blocks a commit that contains a secret. In CI, fails on a secret in the checked-out commit. |
| [GitHub push protection](https://docs.github.com/en/code-security/secret-scanning/introduction/about-push-protection) | Security | Rejects a push that contains a known secret format. Public repositories. |
| [GitHub secret scanning](https://docs.github.com/en/code-security/secret-scanning/introduction/about-secret-scanning) | Security | Alerts on secrets already in the repository, history included. Public repositories. |
| [zizmor](https://docs.zizmor.sh/) | Security | Checks GitHub Actions workflows; every action is pinned by commit hash. |
| [ShellCheck](https://www.shellcheck.net/) | Security | Checks shell scripts. |
| [Dependabot](https://docs.github.com/en/code-security/dependabot) | Zero upkeep, Security | Weekly version updates and security updates for every pinned version. |
| [pre-commit](https://pre-commit.com/) | Enforcement | Runs the text checks on every commit, and in CI from the same file. |
| [GitHub Actions](https://docs.github.com/en/actions) | Enforcement | Runs the `check` job on every pull request. |
| [Branch protection](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches) | Enforcement | Requires the `check` job before a merge. Public repositories, or GitHub Pro. |
| [OpenSpec](https://github.com/Fission-AI/OpenSpec) | AI workflow | *Per repository.* Spec-driven changes; its generated files are regenerated on each Dependabot bump. |
| [simplicity-rules](https://github.com/csggnn/simplicity-rules) | AI workflow | *Per repository.* Claude Code plugin with coding rules. |
| [CodeRabbit](https://www.coderabbit.ai/) | AI workflow | *Per repository.* Reviews pull requests. |

The documentation, `CLAUDE.md`, Sync and the license complete the zero-upkeep concern; see
[What a run does](#what-a-run-does).

## Enforcement

The same checks run on your machine and on GitHub, and a merge needs them to pass.

```mermaid
flowchart TD
    A("<b>pre-commit</b><br>on your machine") -->|push, open a pull request| B("<b>CI</b>: the check job<br>on GitHub Actions")
    B -->|status check| C("<b>Branch protection</b><br>on GitHub")
    D("<b>Dependabot</b><br>minor or patch update") -->|auto-merge waits for| C
    C --> E(["Merge into the default branch"])
```

| Stage | When | What it does |
|---|---|---|
| pre-commit | Every commit, on the staged files | Runs the hygiene hooks, Ruff lint and format in report-only mode, `uv-lock`, shellcheck, gitleaks and zizmor. Any failure stops the commit. Tests and pyright need the project's packages, so they run in CI. |
| CI | Every pull request, and every push to the default branch | One job, `check`: pre-commit on all files, a gitleaks scan of the checked-out commit, `uv sync --locked`, the tests, pyright, and OpenSpec validation when used. Each step runs even after a failure, so one run shows every failure. A podman project adds a job that runs the tests in the built image. |
| Branch protection | Every merge into the default branch | Requires a pull request whose `check` job passed, for admins too. No approving review is needed, and a pull request need not be rebased when the default branch moves. |

`.pre-commit-config.yaml` is the single definition of the text checks: CI runs the same
file, so local and CI results match.

Commit hooks never change files. Ruff fixes run on request:

```
uvx pre-commit run ruff-fix --hook-stage manual --all-files
uvx pre-commit run ruff-format-fix --hook-stage manual --all-files
```

### Dependency updates

Dependabot bumps every pinned version weekly, after a 7-day cooldown: GitHub Actions by
commit hash, pre-commit hooks by `rev`, Python packages through the lockfile, OpenSpec
through `package.json`, and container base images. Minor and patch updates are grouped per
ecosystem, and the `dependabot-automerge` workflow turns on GitHub's auto-merge for them.
GitHub then merges once the `check` job passes. Major updates wait for you.

GitHub deletes the branch of each merged pull request.

### Public and private repositories

Branch protection needs a public repository, or GitHub Pro for a private one. Without it,
auto-merge has no required check to wait for, so the skill leaves it out and Dependabot
pull requests need a manual merge. GitHub push protection and secret scanning are also
public-repository features on GitHub Free.

## What a run does

| Step | What happens |
|---|---|
| Detect | Reads the repository and its GitHub settings, and changes nothing. Stops when there is no GitHub remote, or for a Python repo on neither uv nor podman. |
| Mode | **Setup** for a repository without the skill's pre-commit and CI files; **Sync** for one set up earlier. |
| Ask | Project type for an empty repository, the optional tools, and the license when there is none. |
| Apply | Writes the files from `templates/` and merges into existing config. Versions are resolved at run time, never from memory. |
| Publish | Runs every check once, commits one commit per tool on a branch, opens a pull request and waits for CI. Then asks one confirmation for all GitHub settings. |
| Report | Lists each tool as added, present, skipped or failed, and the manual steps left. |

### Sync

Sync brings a repository set up earlier to the current templates, so it ends where a fresh
setup would. Versions are left to Dependabot. On top of the setup steps it:

- keeps lines marked with an `# exception:` comment and its reason;
- asks about each unmarked line that is not in the template: remove it, or keep it with an
  `# exception:` comment, so the answer is recorded and the question does not come back;
- rewrites the text between the `setup-repo:start` and `setup-repo:end` markers in
  `CLAUDE.md`, and leaves the rest of the file alone;
- updates callers of hooks that were renamed;
- comments `@dependabot rebase` on older Dependabot pull requests when it adds the auto-merge
  workflow, and lists the ones still waiting for you.

## Scope

- GitHub repositories only.
- Python projects on uv, or on podman when the tests run in a container. A Python repository
  on plain pip stops the run with a migration checklist to uv, and nothing is changed.
- Repositories with no Python get the base layer: pre-commit, CI, Dependabot and the GitHub
  settings.

## Layers

| Layer | Applies to | Adds |
|---|---|---|
| Base | Every repository | pre-commit, CI, Dependabot, branch protection, auto-merge, secret scanning, `.editorconfig`, `.gitignore`, license, docs, `CLAUDE.md`; optional CodeRabbit, OpenSpec, simplicity-rules |
| Python | Repositories with Python code | Ruff, and for a uv project pytest and pyright |
| podman | Python repositories whose tests run in a container | A CI job that builds the image with podman and runs the tests in it |

## Files

`templates/` holds the standard files that every repository receives. `SKILL.md` holds the
instructions the agent follows.
