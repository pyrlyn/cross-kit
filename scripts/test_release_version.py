#!/usr/bin/env python3
import unittest

from release_version import parse_version, project_version, select_version


class ReleaseVersionTests(unittest.TestCase):
    def test_initial_preserves_project_version(self):
        self.assertEqual(select_version("initial", [], "1.0.0"), "1.0.0")

    def test_initial_rejects_existing_stable_tag(self):
        with self.assertRaises(ValueError):
            select_version("initial", ["v0.1.0"], "1.0.0")

    def test_bump_requires_existing_stable_tag(self):
        with self.assertRaises(ValueError):
            select_version("patch", ["v2.0.0-beta"], "1.0.0")

    def test_numeric_order_and_patch(self):
        self.assertEqual(select_version("patch", ["v1.9.12", "v1.10.2"], "1.0.0"), "1.10.3")

    def test_minor_resets_patch(self):
        self.assertEqual(select_version("minor", ["v1.10.2"], "1.0.0"), "1.11.0")

    def test_major_resets_minor_and_patch(self):
        self.assertEqual(select_version("major", ["v1.10.2"], "1.0.0"), "2.0.0")

    def test_ignores_prerelease_and_nonversion_tags(self):
        self.assertEqual(select_version("patch", ["v1.2.3", "v9.0.0-rc.1", "nightly", "v01.2.3"], "1.0.0"), "1.2.4")

    def test_invalid_semver_rejected(self):
        for value in ["1.0", "01.0.0", "1.0.0-beta", "v1.0.0", "-1.0.0"]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                parse_version(value)

    def test_project_version_must_be_unique_and_valid(self):
        self.assertEqual(project_version('settings:\n  MARKETING_VERSION: "1.0.0"\n'), "1.0.0")
        for contents in ["", "MARKETING_VERSION: 1.0", "MARKETING_VERSION: 1.0.0\nMARKETING_VERSION: 2.0.0"]:
            with self.subTest(contents=contents), self.assertRaises(ValueError):
                project_version(contents)

    def test_invalid_bump_rejected(self):
        with self.assertRaises(ValueError):
            select_version("other", ["v1.0.0"], "1.0.0")


if __name__ == "__main__":
    unittest.main()
