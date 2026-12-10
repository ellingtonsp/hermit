#!/bin/bash
# Runs on the maintainer's Mac before every job its runner takes (ACTIONS_RUNNER_HOOK_JOB_STARTED), and fails
# the job unless it comes from this repo's own branches or a run a maintainer started. A pull request can
# change the workflow file, including which runner it asks for, but not this script: install-ci-runner.sh
# copies it onto the Mac, and the runner uses that copy.
case "$GITHUB_EVENT_NAME" in
    pull_request)
        head=$(plutil -extract pull_request.head.repo.full_name raw -o - "$GITHUB_EVENT_PATH" 2>/dev/null)
        if [ "$head" != "$GITHUB_REPOSITORY" ]; then
            echo "This runner only builds $GITHUB_REPOSITORY's own branches, not ${head:-a deleted fork}." >&2
            exit 1
        fi ;;
    workflow_dispatch | push) ;;  # only someone with write access can start these
    *)
        echo "This runner doesn't take $GITHUB_EVENT_NAME jobs." >&2
        exit 1 ;;
esac
