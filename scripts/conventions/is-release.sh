#!/usr/bin/env bash
# Passes if PR_HEAD and PR_HEAD_REPO are the ones of the pull request of release-please.
# A fork can use the same branch name, not the repository.
set -euo pipefail

[[ "${PR_HEAD-}" == release-please--branches--main && -n "${PR_HEAD_REPO-}" && "${PR_HEAD_REPO-}" == "${GITHUB_REPOSITORY-}" ]]
