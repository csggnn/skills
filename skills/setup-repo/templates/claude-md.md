## Development
<!-- setup-repo:start (rewritten by setup-repo sync) -->
- Checks: `uvx pre-commit run --all-files`. Commit hooks report Ruff findings and change nothing.
- Ruff fixes: `uvx pre-commit run ruff-fix --hook-stage manual --all-files`, then `ruff-format-fix`.
- `DEFAULT_BRANCH` accepts only pull requests that pass the `check` CI job.
<!-- setup-repo:end -->
