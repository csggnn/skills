#!/usr/bin/env bash
# Classifies the local branches and worktrees of a git repository and deletes them.
#
# Usage:
#   clean-task-workspaces.sh plan           fetch, prune, print one line per item
#   clean-task-workspaces.sh clean-safe     fetch, prune, delete safe items, fast-forward
#   clean-task-workspaces.sh show <branch>  print what deleting <branch> loses
#   clean-task-workspaces.sh remove <branch>
#                                           delete <branch>, its worktree and its
#                                           origin branch, forcing a dirty worktree
#
# Output lines are tab-separated:
#   <class> <branch> <worktree or -> <origin branch or -> <reason>
# Worktree paths are relative to the main checkout when inside it.
#   deleted <branch> <tip sha> <worktree or -> <origin branch or ->
#   fast-forward <branch or skipped> <sha or reason>
#   note <text>
# Classes:
#   safe     merged, no commits outside the default branch and the remote, clean
#            worktree, origin branch at the merged commit
#   at-risk  deleting it loses uncommitted changes, commits or unmerged work
#   keep     never deleted: open PR, current worktree, locked worktree, detached
#            HEAD, upstream on a remote other than origin, dirty main checkout
#
# The default branch is never listed. Commands run against the main checkout, so the
# script works from any worktree. A PR is looked up with `gh` by head branch name;
# without `gh` or `origin`, merged means "an ancestor of the default branch".
set -euo pipefail

die() {
    printf '%s\n' "$*" >&2
    exit 1
}

g() { git -C "$main" "$@"; }

realdir() { (cd "$1" 2>/dev/null && pwd -P) || printf '%s\n' "$1"; }

init() {
    here=$(realdir "$(git rev-parse --show-toplevel)")
    main=$(realdir "$(git worktree list --porcelain | sed -n '1s/^worktree //p')")
    has_origin=0
    if g remote get-url origin >/dev/null 2>&1; then has_origin=1; fi
}

refresh() {
    if ((has_origin)); then g fetch --quiet --prune origin; fi
    g worktree prune
}

resolve_base() {
    if ((has_origin)); then
        if ! base=$(g symbolic-ref --quiet --short refs/remotes/origin/HEAD); then
            g remote set-head origin --auto >/dev/null
            base=$(g symbolic-ref --quiet --short refs/remotes/origin/HEAD) ||
                die "origin has no default branch"
        fi
        default=${base#origin/}
    else
        default=""
        for name in main master; do
            if g show-ref --verify --quiet "refs/heads/$name"; then
                default=$name
                break
            fi
        done
        [[ -n $default ]] || die "no origin and no local main or master branch"
        base=$default
        notes+=("no origin: merged means an ancestor of $base")
    fi
}

load_prs() {
    declare -gA pr_state=() pr_number=() pr_oid=() pr_title=() pr_url=()
    gh_ok=0
    local out name state number oid url title
    if ((has_origin)) && command -v gh >/dev/null &&
        out=$(cd "$main" && gh pr list --state all --limit 500 \
            --json headRefName,state,number,headRefOid,url,title \
            --jq '.[] | [.headRefName, .state, .number, .headRefOid, .url, .title] | @tsv' \
            2>/dev/null); then
        gh_ok=1
        # gh lists the newest PR first; the first PR per head branch wins.
        while IFS=$'\t' read -r name state number oid url title; do
            [[ -n $name && -z ${pr_state[$name]+x} ]] || continue
            pr_state[$name]=$state
            pr_number[$name]=$number
            pr_oid[$name]=$oid
            pr_url[$name]=$url
            pr_title[$name]=$title
        done <<<"$out"
    elif ((has_origin)); then
        notes+=("gh unavailable: merged means an ancestor of $base")
    fi
}

load_worktrees() {
    declare -gA wt_of=() wt_locked=()
    detached=()
    local key value path=""
    while read -r key value; do
        case $key in
        worktree) path=$(realdir "$value") ;;
        branch) wt_of[${value#refs/heads/}]=$path ;;
        detached) detached+=("$path") ;;
        locked) wt_locked[$path]=1 ;;
        esac
    done < <(g worktree list --porcelain)
}

load() {
    notes=()
    init
    if [[ ${1:-} == fetch ]]; then refresh; fi
    resolve_base
    load_prs
    load_worktrees
    if [[ $here != "$main" ]]; then notes+=("main checkout: $main"); fi
}

is_dirty() { [[ -n $(git -C "$1" status --porcelain) ]]; }

has_commit() { g cat-file -e "$1^{commit}" 2>/dev/null; }

# Arguments for `git rev-list <branch>` that leave the commits found on no remote,
# not in the default branch and not in the merged PR head.
outside_args() {
    local b=$1
    excl=(--not "$base")
    if ((has_origin)); then excl+=(--remotes); fi
    if [[ ${pr_state[$b]:-} == MERGED ]] && has_commit "${pr_oid[$b]}"; then
        excl+=("${pr_oid[$b]}")
    fi
}

# Sets cls, reason, wt, rb and sha for local branch $1.
classify() {
    local b=$1 upstream merged=0 n rsha
    local -a risks=()
    sha=$(g rev-parse --verify --quiet "refs/heads/$b")
    wt=${wt_of[$b]:-}
    rb=""
    upstream=$(g for-each-ref --format='%(upstream:short)' "refs/heads/$b")
    if [[ -n $upstream && $upstream != origin/* ]]; then
        cls=keep reason="upstream on ${upstream%%/*}"
        return
    fi
    local rname=${upstream#origin/}
    [[ -n $rname ]] || rname=$b
    if ((has_origin)) && g show-ref --verify --quiet "refs/remotes/origin/$rname"; then
        rb=$rname
    fi

    if [[ -n $wt && $wt == "$here" && $wt != "$main" ]]; then
        cls=keep reason="current worktree"
        return
    fi
    if [[ -n $wt && -n ${wt_locked[$wt]:-} ]]; then
        cls=keep reason="locked worktree"
        return
    fi
    if [[ $wt == "$main" ]] && is_dirty "$main"; then
        cls=keep reason="main checkout has uncommitted changes"
        return
    fi
    if [[ ${pr_state[$b]:-} == OPEN ]]; then
        cls=keep reason="PR #${pr_number[$b]} open"
        return
    fi

    if [[ ${pr_state[$b]:-} == MERGED ]] || g merge-base --is-ancestor "$sha" "$base"; then
        merged=1
    fi
    if [[ -n $wt && $wt != "$main" ]] && is_dirty "$wt"; then
        risks+=("uncommitted changes")
    fi
    outside_args "$b"
    n=$(g rev-list --count "$sha" "${excl[@]}")
    if ((n > 0)); then risks+=("$n commits on no remote"); fi
    if ((!merged)); then
        if [[ ${pr_state[$b]:-} == CLOSED ]]; then
            risks+=("PR #${pr_number[$b]} closed without merge")
        elif ((gh_ok)); then
            risks+=("not merged, no PR")
        else
            risks+=("not merged")
        fi
    elif [[ -n $rb ]]; then
        rsha=$(g rev-parse "refs/remotes/origin/$rb")
        if [[ $rsha != "${pr_oid[$b]:-}" ]] && ! g merge-base --is-ancestor "$rsha" "$base"; then
            risks+=("origin/$rb has commits after the merge")
        fi
    fi

    if ((${#risks[@]} == 0)); then
        cls=safe
        if [[ ${pr_state[$b]:-} == MERGED ]]; then
            reason="PR #${pr_number[$b]} merged"
        else
            reason="merged into $base"
        fi
    else
        cls=at-risk
        reason=$(printf '%s; ' "${risks[@]}")
        reason=${reason%; }
    fi
}

branches() { g for-each-ref --format='%(refname:short)' refs/heads; }

print_notes() {
    local n
    for n in "${notes[@]}"; do printf 'note\t%s\n' "$n"; done
}

# Worktree path relative to the main checkout, or "-".
wt_col() { if [[ -n $wt ]]; then printf '%s' "${wt#"$main"/}"; else printf -- -; fi; }

remote_col() { if [[ -n $rb ]]; then printf 'origin/%s' "$rb"; else printf -- -; fi; }

print_item() {
    printf '%s\t%s\t%s\t%s\t%s\n' "$cls" "$1" "$(wt_col)" "$(remote_col)" "$reason"
}

print_detached() {
    local p
    for p in "${detached[@]}"; do
        [[ $p != "$main" ]] || continue
        printf 'keep\t-\t%s\t-\tdetached HEAD\n' "${p#"$main"/}"
    done
}

delete_item() {
    local b=$1 force=${2:-}
    if [[ -n $wt ]]; then
        if [[ $wt == "$main" ]]; then
            g switch --quiet "$default"
        elif [[ -n $force ]]; then
            g worktree remove --force "$wt"
        else
            g worktree remove "$wt"
        fi
    fi
    g branch --quiet -D "$b"
    if [[ -n $rb ]]; then g push --quiet origin --delete "$rb"; fi
    printf 'deleted\t%s\t%s\t%s\t%s\n' "$b" "$sha" "$(wt_col)" "$(remote_col)"
}

fast_forward() {
    ((has_origin)) || return 0
    local cur
    cur=$(g symbolic-ref --quiet --short HEAD || true)
    if [[ $cur != "$default" ]]; then
        printf 'fast-forward\tskipped\tmain checkout is not on %s\n' "$default"
    elif [[ -n $(g status --porcelain --untracked-files=no) ]]; then
        printf 'fast-forward\tskipped\tmain checkout has uncommitted changes\n'
    elif g merge --ff-only --quiet "$base" >/dev/null 2>&1; then
        printf 'fast-forward\t%s\t%s\n' "$default" "$(g rev-parse --short HEAD)"
    else
        printf 'fast-forward\tskipped\t%s has commits not in %s\n' "$default" "$base"
    fi
}

cmd_plan() {
    load fetch
    print_notes
    local b
    while read -r b; do
        [[ $b != "$default" ]] || continue
        classify "$b"
        print_item "$b"
    done < <(branches)
    print_detached
}

cmd_clean_safe() {
    load fetch
    print_notes
    local b
    while read -r b; do
        [[ $b != "$default" ]] || continue
        classify "$b"
        if [[ $cls == safe ]]; then
            delete_item "$b"
        else
            print_item "$b"
        fi
    done < <(branches)
    print_detached
    fast_forward
}

require_branch() {
    [[ -n ${1:-} ]] || die "missing branch name"
    g show-ref --verify --quiet "refs/heads/$1" || die "no local branch $1"
    [[ $1 != "$default" ]] || die "$1 is the default branch"
}

cmd_show() {
    load
    local b=${1:-}
    require_branch "$b"
    classify "$b"
    print_item "$b"
    printf 'last commit: %s\n' "$(g log -1 --format='%cs %h %s' "$sha")"
    if [[ -n ${pr_state[$b]:-} ]]; then
        printf 'PR: #%s %s %s %s\n' "${pr_number[$b]}" "${pr_state[$b]}" "${pr_title[$b]}" "${pr_url[$b]}"
    fi
    if [[ -n $wt && $wt != "$main" ]]; then
        local status
        status=$(git -C "$wt" status --porcelain)
        if [[ -n $status ]]; then
            printf 'uncommitted changes (%s files, lost on delete):\n' "$(wc -l <<<"$status")"
            head -n 10 <<<"$status"
        fi
    fi
    outside_args "$b"
    local commits
    commits=$(g log --format='%h %cs %s' "$sha" "${excl[@]}")
    if [[ -n $commits ]]; then
        printf 'commits on no remote (%s):\n' "$(wc -l <<<"$commits")"
        head -n 10 <<<"$commits"
    fi
}

cmd_remove() {
    load
    local b=${1:-}
    require_branch "$b"
    classify "$b"
    [[ $cls != keep ]] || die "$b is kept: $reason"
    delete_item "$b" force
}

case ${1:-} in
plan) cmd_plan ;;
clean-safe) cmd_clean_safe ;;
show) cmd_show "${2:-}" ;;
remove) cmd_remove "${2:-}" ;;
*) die "usage: $(basename "$0") plan | clean-safe | show <branch> | remove <branch>" ;;
esac
