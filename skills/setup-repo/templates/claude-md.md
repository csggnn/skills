## Development
<!-- setup-repo:start (rewritten by setup-repo sync) -->
- Checks: `uvx pre-commit run --all-files`.
<!-- block: Ruff -->
- Commit hooks report Ruff findings and change nothing. Fixes: `uvx pre-commit run ruff-fix --hook-stage manual --all-files`, then `ruff-format-fix`.
<!-- end block -->
- `DEFAULT_BRANCH` accepts only pull requests that pass the `check` CI job.
<!-- setup-repo:end -->
