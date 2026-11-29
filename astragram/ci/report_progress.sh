#!/bin/bash
# Publishes the build's progress as a commit status ("build-progress"), so it can be followed while the job runs
# (GitHub serves a job's log only once the job has finished). Reads Bazel's "[done / total]" lines from the log.
#   report_progress.sh <log file> <state> [final note]
#   state "loop": every 60 s until killed, as "pending"; "success"/"failure": one final status.
# Never fails the build: every error is ignored.
LOG="$1"
STATE="$2"
NOTE="${3:-}"
START=$(date +%s)

post() {
  local state="$1" text="$2"
  curl -sS -o /dev/null -X POST \
    -H "Authorization: Bearer ${GH_TOKEN}" -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/${GITHUB_REPOSITORY}/statuses/${GITHUB_SHA}" \
    -d "{\"state\":\"${state}\",\"context\":\"build-progress\",\"description\":\"${text}\",\"target_url\":\"${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}\"}" || true
}

progress() {
  # The last "[7,800 / 10,150]" in the log, as "7800/10150".
  grep -aoE '\[[0-9,]+ / [0-9,]+\]' "$LOG" 2>/dev/null | tail -n 1 | tr -d '[], ' | sed 's#/# / #'
}

if [ "$STATE" = "loop" ]; then
  while true; do
    P=$(progress)
    MIN=$(( ($(date +%s) - START) / 60 ))
    post pending "${CONFIGURATION:-build} attempt ${ATTEMPT:-1}: ${P:-starting} (${MIN} min)"
    sleep 60
  done
else
  P=$(progress)
  post "$STATE" "${CONFIGURATION:-build}: ${NOTE} ${P}"
fi
exit 0
