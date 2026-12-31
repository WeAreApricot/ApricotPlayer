#!/bin/sh
# Succeeds when the Rust CI job of one system already passed for exactly
# these files. A skipped job does not count. Anything it cannot find out
# counts as not passed.
# Usage: rust/scripts/ci_passed.sh macOS|Windows <git tree>   (needs gh)
set -eu
SYSTEM=$1
TREE=$2
REPOSITORY=WeAreApricot/ApricotPlayer
[ -n "$TREE" ] || exit 1

RUNS=$(gh api "repos/$REPOSITORY/actions/workflows/rust-ci.yml/runs?status=success&per_page=50" \
    --jq ".workflow_runs[] | select(.head_commit.tree_id == \"$TREE\") | .id") || exit 1
for RUN in $RUNS; do
    PASSED=$(gh api "repos/$REPOSITORY/actions/runs/$RUN/jobs" \
        --jq ".jobs[] | select(.name == \"$SYSTEM\" and .conclusion == \"success\") | .id") || exit 1
    if [ -n "$PASSED" ]; then exit 0; fi
done
exit 1
