"""Validate conventional subjects without evaluating untrusted GitHub input."""

import json
import os
import re
import subprocess
import sys

PATTERN = re.compile(
    r"(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)"
    r"(\([a-zA-Z0-9._/-]+\))?!?: \S.*"
)


def main() -> int:
    with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as event_file:
        event = json.load(event_file)

    subjects = []
    if "pull_request" in event:
        pr = event["pull_request"]
        subjects.append(pr["title"])
        revision = f"{pr['base']['sha']}..{pr['head']['sha']}"
    else:
        revision = f"{event['before']}..{event['after']}"

    output = subprocess.check_output(
        ["git", "log", "--format=%s", revision, "--"], text=True
    )
    subjects.extend(output.splitlines())
    invalid = [subject for subject in subjects if not PATTERN.fullmatch(subject)]
    if invalid:
        for subject in invalid:
            print(f"Invalid conventional subject: {subject!r}")
        return 1
    print(f"Validated {len(subjects)} conventional subjects")
    return 0


if __name__ == "__main__":
    sys.exit(main())
