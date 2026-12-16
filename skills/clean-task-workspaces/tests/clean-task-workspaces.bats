#!/usr/bin/env bats
# Each test builds a repository with a local bare `origin` and a fake `gh` that reads
# the PR list from $FAKE_GH_JSON.

setup() {
    # A git hook runs with GIT_DIR and GIT_INDEX_FILE of the repository being committed.
    # shellcheck disable=SC2046
    unset $(git rev-parse --local-env-vars)
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
    export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
    PATH="$BATS_TEST_DIRNAME/bin:$PATH"
    script="$BATS_TEST_DIRNAME/../scripts/clean-task-workspaces.sh"
    root=$BATS_TEST_TMPDIR
    git init -q --bare -b main "$root/origin.git"
    git init -q -b main "$root/repo"
    cd "$root/repo" || return
    echo .trees/ >.gitignore
    echo KEY= >.env
    git add .gitignore .env
    git commit -qm init
    git remote add origin "$root/origin.git"
    git push -q -u origin main
    git remote set-head origin --auto >/dev/null
    echo '[]' >"$root/prs.json"
    export FAKE_GH_JSON="$root/prs.json"
}

# Creates worktree .trees/<name> on a new branch <name> with one commit.
task() {
    git worktree add -q --no-track -b "$1" ".trees/$1" origin/main
    echo "$1" >".trees/$1/$1.txt"
    git -C ".trees/$1" add "$1.txt"
    git -C ".trees/$1" commit -qm "$1"
}

push() { git -C ".trees/$1" push -q -u origin "$1"; }

# Runs a command in a separate clone of origin, as a merge on GitHub would.
on_origin() {
    git clone -q "$root/origin.git" "$root/remote-clone"
    (cd "$root/remote-clone" && "$@")
    rm -rf "$root/remote-clone"
}

merge_commit() {
    git merge -q --no-ff -m "Merge $1" "origin/$1"
    git push -q origin main
}

squash_merge() {
    git merge -q --squash "origin/$1" >/dev/null
    git commit -qm "$1 (squash)"
    git push -q origin main
    git push -q origin --delete "$1"
}

# pr <branch> <state> <number> <head sha>: adds a PR as the newest in the list.
pr() {
    jq --arg b "$1" --arg s "$2" --argjson n "$3" --arg o "${4:-0}" \
        '[{headRefName: $b, state: $s, number: $n, headRefOid: $o, url: "u", title: "t"}] + .' \
        "$FAKE_GH_JSON" >"$root/prs.tmp"
    mv "$root/prs.tmp" "$FAKE_GH_JSON"
}

# Fails when the command succeeds. Bats ignores the status of `! <command>`.
refute() {
    if "$@"; then return 1; fi
}

# has_line <field 1> <field 2> [<last field substring>]
has_line() {
    awk -F'\t' -v a="$1" -v b="$2" -v r="${3:-}" \
        '$1 == a && $2 == b && index($NF, r) { found = 1 } END { exit !found }' <<<"$output"
}

@test "merged branch: clean-safe deletes worktree, branch and origin branch" {
    task a
    push a
    on_origin merge_commit a
    run "$script" plan
    [ "$status" -eq 0 ]
    has_line safe a "merged into origin/main"
    refute has_line safe main
    run "$script" clean-safe
    [ "$status" -eq 0 ]
    has_line deleted a
    has_line fast-forward main
    [ ! -d .trees/a ]
    refute git show-ref --verify --quiet refs/heads/a
    refute git ls-remote --exit-code origin a
    [ "$(git rev-parse main)" = "$(git rev-parse origin/main)" ]
}

@test "squash-merged PR with deleted origin branch is safe" {
    task b
    push b
    pr b MERGED 2 "$(git rev-parse b)"
    on_origin squash_merge b
    run "$script" plan
    has_line safe b "PR #2 merged"
}

@test "squash-merged branch without gh is at-risk" {
    task b
    push b
    on_origin squash_merge b
    unset FAKE_GH_JSON
    run "$script" plan
    [[ $output == *$'note\tgh unavailable'* ]]
    has_line at-risk b "1 commits on no remote"
}

@test "dirty worktree is at-risk until removed explicitly" {
    task c
    push c
    on_origin merge_commit c
    echo wip >.trees/c/wip.txt
    run "$script" clean-safe
    has_line at-risk c "uncommitted changes"
    [ -d .trees/c ]
    run "$script" show c
    [[ $output == *"uncommitted changes (1 files"* ]]
    [[ $output == *"wip.txt"* ]]
    run "$script" remove c
    [ "$status" -eq 0 ]
    has_line deleted c
    [ ! -d .trees/c ]
    refute git ls-remote --exit-code origin c
}

@test "unpushed branch without PR is at-risk" {
    task d
    run "$script" plan
    has_line at-risk d "1 commits on no remote; not merged, no PR"
    run "$script" show d
    [[ $output == *"commits on no remote (1)"* ]]
}

@test "open PR is kept and remove refuses it" {
    task e
    push e
    pr e OPEN 5
    run "$script" plan
    has_line keep e "PR #5 open"
    run "$script" remove e
    [ "$status" -eq 1 ]
    [ -d .trees/e ]
}

@test "the worktree the script runs in is kept" {
    task f
    push f
    on_origin merge_commit f
    cd .trees/f
    run "$script" clean-safe
    has_line keep f "current worktree"
    [ -d "$root/repo/.trees/f" ]
}

@test "main checkout on a merged branch switches to the default branch" {
    git switch -q -c g
    echo g >g.txt
    git add g.txt
    git commit -qm g
    git push -q -u origin g
    on_origin merge_commit g
    run "$script" clean-safe
    has_line deleted g
    [ "$(git branch --show-current)" = main ]
    [ "$(git rev-parse main)" = "$(git rev-parse origin/main)" ]
}

@test "a skip-worktree file with local edits does not block removal" {
    task h
    git -C .trees/h update-index --skip-worktree .env
    echo KEY=secret >.trees/h/.env
    push h
    on_origin merge_commit h
    run "$script" clean-safe
    has_line deleted h
    [ ! -d .trees/h ]
}

@test "origin branch with commits after the merged PR head is at-risk" {
    task i
    push i
    pr i MERGED 9 "$(git rev-parse i)"
    on_origin merge_commit i
    add_commit() {
        git switch -q i
        echo more >more.txt
        git add more.txt
        git commit -qm more
        git push -q origin i
    }
    on_origin add_commit
    run "$script" plan
    has_line at-risk i "origin/i has commits after the merge"
}

@test "locked worktree is kept" {
    task j
    push j
    on_origin merge_commit j
    git worktree lock .trees/j
    run "$script" plan
    has_line keep j "locked worktree"
}
