#!/usr/bin/env bash
# Fails when a pull request still has something to discuss. Reads the JSON of pr-state.sh.
# Usage: pr-state.sh <pull request> | check-discussion.sh
set -euo pipefail

state="$(cat)"
if ! jq -e '.pullRequest | type == "object"' <<<"$state" >/dev/null 2>&1; then
  echo "discussion: there is no data of the pull request, so nothing can be checked" >&2
  exit 1
fi

problems="$(jq -r '
  .issue as $issue | .pullRequest as $pr |
  if .release == true then empty # the pull request of release-please has no issue
  elif $issue == null then "the issue in the branch name does not exist"
  else
    (if $issue.state != "OPEN" then
      "#\($issue.number) is closed; open it again, or use an open issue, so the discussion has a place" else empty end),
    (if any($issue.labels.nodes[]; .name == "accepted") | not then
      "#\($issue.number) does not have the accepted label; a maintainer accepts the issue first" else empty end),
    ($issue.labels.nodes[] | select(.name | IN("duplicate", "wontfix", "invalid", "cannot-reproduce")) |
      "#\($issue.number) was rejected with the \(.name) label; read the reason in the issue" ),
    (if any($issue.labels.nodes[]; .name == "needs-decision") then
      "#\($issue.number) has the needs-decision label; write the decision in the issue and remove the label" else empty end),
    ($issue.blockedBy.nodes[] | select(.state == "OPEN") | "#\($issue.number) is blocked by #\(.number)")
  end,
  (if $pr.reviewDecision == "CHANGES_REQUESTED" then "a review asks for changes" else empty end),
  ($pr.reviewThreads.nodes | map(select(.isResolved | not)) | group_by(.path)[] |
    "\(length) review comment(s) not resolved in \(.[0].path)")
' <<<"$state")"

if [[ -n "$problems" ]]; then
  while IFS= read -r problem; do echo "discussion: $problem" >&2; done <<<"$problems"
  exit 1
fi
echo "discussion: nothing is pending"
