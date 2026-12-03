"""Exercise App Store release routing without Apple credentials or network calls."""

import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest


PROJECT = Path(__file__).resolve().parents[1]
ISSUER_ID = "00000000-1111-2222-3333-444444444444"


class AppStoreReleaseTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.project = root / "project"
        self.project.mkdir()
        for name in ("release_app_store.sh", "fix_macos_archive_frameworks.sh",
                     "check_macos_archive_frameworks.sh"):
            shutil.copy2(PROJECT / name, self.project / name)

        self.credentials = root.resolve() / "credentials with spaces"
        self.credentials.mkdir()
        self.key = self.credentials / "AuthKey_TESTKEY123.p8"
        self.key.write_text("test fixture\n")
        (self.credentials / "issuer-id").write_text(f"{ISSUER_ID}\n")

        self.log = root / "calls.jsonl"
        for name in ("flutter", "xcodebuild"):
            command = root / name
            command.write_text(f"#!{sys.executable}\n" + '''
import json, os, plistlib, sys
from pathlib import Path

args = sys.argv[1:]
with open(os.environ["RELEASE_TEST_LOG"], "a") as log:
    log.write(json.dumps(args) + "\\n")
if "-archivePath" not in args:
    sys.exit(0)
app = Path(args[args.index("-archivePath") + 1]) / "Products/Applications/YunxuLearn.app"
framework = app / "Contents/Frameworks/objective_c.framework"
if args[-1] == "archive":
    if os.environ.get("RELEASE_TEST_ARCHIVE_FAIL"):
        sys.exit(8)
    if "macosx" in args:
        (framework / "Versions/A/Resources").mkdir(parents=True)
        (framework / "Versions/Current").symlink_to("A")
        (framework / "Resources").symlink_to("Versions/A/Resources")
        info = app / "Contents/Info.plist"
    else:
        app.mkdir(parents=True)
        info = app / "Info.plist"
    info.write_bytes(plistlib.dumps({"CFBundleIdentifier": "com.yunxu.yunxulearn"}))
elif framework.is_dir():
    assert os.readlink(framework / "Resources") == "Versions/Current/Resources"
''')
            command.chmod(0o755)
        self.env = {**os.environ, "PATH": f"{root}:{os.environ['PATH']}",
                    "YUNXULEARN_ASC_DIR": str(self.credentials),
                    "RELEASE_TEST_LOG": str(self.log)}

    def run_release(self, *args):
        result = subprocess.run(["bash", "./release_app_store.sh", *args],
                                cwd=self.project, env=self.env, text=True,
                                capture_output=True, timeout=15)
        calls = ([json.loads(line) for line in self.log.read_text().splitlines()]
                 if self.log.exists() else [])
        return result, calls

    def test_ios_exports_locally_with_api_key_for_archive_and_export(self):
        result, (flutter, archive, export) = self.run_release("ios")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(flutter, ["build", "ios", "--release", "--config-only", "--no-codesign"])
        for call in (archive, export):
            self.assertIn("-allowProvisioningUpdates", call)
            for flag, value in (("-authenticationKeyPath", str(self.key)),
                                ("-authenticationKeyID", "TESTKEY123"),
                                ("-authenticationKeyIssuerID", ISSUER_ID)):
                self.assertEqual(call[call.index(flag) + 1], value)
        options = plistlib.loads(Path(export[export.index("-exportOptionsPlist") + 1]).read_bytes())
        self.assertEqual(options, {"method": "app-store-connect", "destination": "export",
                                   "signingStyle": "automatic", "manageAppVersionAndBuildNumber": False})

    def test_macos_repairs_archive_before_upload_and_can_retry_it(self):
        result, (_, archive, upload) = self.run_release("macos", "--upload")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("generic/platform=macOS", archive)
        self.assertIn("RESULT: PASS", result.stdout)
        options = plistlib.loads(Path(upload[upload.index("-exportOptionsPlist") + 1]).read_bytes())
        self.assertEqual(options["destination"], "upload")

        self.log.unlink()
        archive_path = archive[archive.index("-archivePath") + 1]
        result, calls = self.run_release("macos", "--upload", "--archive", archive_path)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([call[0] for call in calls], ["-exportArchive"])

    def test_missing_key_stops_before_any_build(self):
        self.key.unlink()
        result, calls = self.run_release("ios", "--upload")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("AuthKey_<KEY_ID>.p8", result.stderr)
        self.assertEqual(calls, [])

    def test_failed_archive_does_not_attempt_upload(self):
        self.env["RELEASE_TEST_ARCHIVE_FAIL"] = "1"
        result, calls = self.run_release("macos", "--upload")
        self.assertEqual(result.returncode, 8)
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[1][-1], "archive")


if __name__ == "__main__":
    unittest.main()
