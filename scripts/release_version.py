#!/usr/bin/env python3
"""Plan releases from the existing Xcode version or latest stable semantic tag."""
import argparse
import re
import subprocess
from pathlib import Path

SEMVER = re.compile(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")


def parse_version(value):
    match = SEMVER.fullmatch(value)
    if not match:
        raise ValueError(f"not a canonical semantic version: {value!r}")
    return tuple(map(int, match.groups()))


def project_version(contents):
    values = re.findall(r"""^[ \t]*MARKETING_VERSION:[ \t]*(["']?)([0-9.]+)\1[ \t]*$""", contents, re.M)
    if len(values) != 1:
        raise ValueError("expected exactly one MARKETING_VERSION in project.yml")
    value = values[0][1]
    parse_version(value)
    return value


def select_version(bump, tags, initial):
    parse_version(initial)
    stable = [parse_version(tag[1:]) for tag in tags if tag.startswith("v") and SEMVER.fullmatch(tag[1:])]
    if bump == "initial":
        if stable:
            raise ValueError("initial release is only allowed when no stable version tag exists")
        return initial
    if bump not in ("major", "minor", "patch"):
        raise ValueError("bump must be initial, major, minor, or patch")
    if not stable:
        raise ValueError("no stable version tag exists; select initial for the first release")
    major, minor, patch = max(stable)
    if bump == "major":
        result = (major + 1, 0, 0)
    elif bump == "minor":
        result = (major, minor + 1, 0)
    else:
        result = (major, minor, patch + 1)
    return ".".join(map(str, result))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("bump", choices=["initial", "major", "minor", "patch"])
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent
    tags = subprocess.check_output(["git", "tag", "--list"], cwd=root, text=True).splitlines()
    try:
        print(select_version(args.bump, tags, project_version((root / "project.yml").read_text())))
    except ValueError as error:
        parser.exit(1, f"Release version: {error}\n")


if __name__ == "__main__":
    main()
