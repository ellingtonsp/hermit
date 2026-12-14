"""Exercise the installed hook with synthetic GitHub events; no network or runner required."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

HOOK = Path(__file__).with_name("ci-runner-job-check.sh")

class RunnerPolicyTests(unittest.TestCase):
    def check(self, allowed, changes=None, event_changes=None, raw=None, remove=None):
        event = {"repository": {"full_name": "owner/demo", "owner": {"login": "owner", "type": "User"}},
                 "inputs": {"private_runner": "true"}}
        event.update(event_changes or {})
        with tempfile.TemporaryDirectory() as directory:
            payload = Path(directory) / "event.json"
            payload.write_text(json.dumps(event) if raw is None else raw)
            env = {"PATH": "/usr/bin:/bin", "GITHUB_REPOSITORY": "owner/demo",
                   "GITHUB_REPOSITORY_OWNER": "owner", "GITHUB_REPOSITORY_OWNER_ID": "123",
                   "GITHUB_ACTOR": "owner", "GITHUB_ACTOR_ID": "123", "GITHUB_TRIGGERING_ACTOR": "owner",
                   "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_REF": "refs/heads/main",
                   "GITHUB_EVENT_PATH": str(payload)}
            env.update(changes or {})
            if remove:
                env.pop(remove)
            result = subprocess.run(["/bin/bash", str(HOOK)], env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode == 0, allowed, result.stdout + result.stderr)

    def test_owner_dispatch(self):
        self.check(True)
        self.check(True, event_changes={"inputs": {"private_runner": True}})

    def test_other_actor_or_rerunner(self):
        for key in ("GITHUB_ACTOR", "GITHUB_TRIGGERING_ACTOR", "GITHUB_ACTOR_ID"):
            with self.subTest(key=key):
                self.check(False, {key: "someone-else"})

    def test_missing_identity_is_denied(self):
        for key in ("GITHUB_ACTOR", "GITHUB_TRIGGERING_ACTOR", "GITHUB_REPOSITORY_OWNER",
                    "GITHUB_ACTOR_ID", "GITHUB_REPOSITORY_OWNER_ID", "GITHUB_EVENT_PATH"):
            with self.subTest(key=key):
                self.check(False, remove=key)

    def test_automatic_and_pull_request_events_are_denied_even_for_owner(self):
        for event in ("pull_request", "pull_request_target", "push", "schedule", "workflow_run", "issue_comment", ""):
            with self.subTest(event=event):
                self.check(False, {"GITHUB_EVENT_NAME": event})

    def test_explicit_opt_in_required(self):
        for value in (False, "false", "", None, 1):
            with self.subTest(value=value):
                self.check(False, event_changes={"inputs": {"private_runner": value}})
        self.check(False, event_changes={"inputs": {}})

    def test_repo_identity_and_branch_required(self):
        self.check(False, {"GITHUB_REPOSITORY": "another/demo"})
        self.check(False, {"GITHUB_REF": "refs/pull/1/merge"})
        self.check(False, {"GITHUB_REF": "refs/tags/v1"})
        self.check(False, event_changes={"repository": {"full_name": "owner/demo", "owner": {"login": "owner", "type": "Organization"}}})

    def test_bad_payload_fails_closed(self):
        for payload in ("", "not json", "null", "[]", "{}"):
            with self.subTest(payload=payload):
                self.check(False, raw=payload)

    def test_python_environment_cannot_disable_validation(self):
        self.check(False, {"PYTHONOPTIMIZE": "1"}, event_changes={"inputs": {"private_runner": False}})

if __name__ == "__main__":
    unittest.main()
