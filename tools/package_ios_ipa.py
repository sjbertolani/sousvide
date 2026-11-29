#!/usr/bin/env python3
"""Build a device app and package an unsigned IPA for a separate signing tool."""

import argparse
import plistlib
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--configuration", choices=("Debug", "Release"), default="Debug")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    derived = root / "build-ios"
    subprocess.run([
        "xcodebuild", "-quiet", "-project", str(root / "ios/OfflineJoule.xcodeproj"),
        "-scheme", "OfflineJoule", "-configuration", args.configuration,
        "-sdk", "iphoneos", "-destination", "generic/platform=iOS",
        "-derivedDataPath", str(derived), "CODE_SIGNING_ALLOWED=NO", "build",
    ], cwd=root, check=True)

    app = derived / "Build/Products" / (args.configuration + "-iphoneos") / "OfflineJoule.app"
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if info.get("CFBundleIdentifier") != "com.sjbertolani.OfflineJoule":
        raise SystemExit("Unexpected bundle identifier; inspect the build before packaging.")
    if info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]:
        raise SystemExit("Expected a physical iPhone build, not a simulator build.")
    binary = app / info["CFBundleExecutable"]
    architectures = subprocess.check_output(["lipo", "-archs", str(binary)], text=True).split()
    if "arm64" not in architectures or "x86_64" in architectures:
        raise SystemExit("Expected an arm64 iPhone executable.")

    output = derived / "sideload/OfflineJoule-unsigned.ipa"
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="ipa-", dir=output.parent) as temporary:
        stage = Path(temporary)
        payload = stage / "Payload"
        payload.mkdir()
        shutil.copytree(app, payload / app.name, symlinks=True,
                        ignore=shutil.ignore_patterns("embedded.mobileprovision", "_CodeSignature", ".DS_Store"))
        archive_path = stage / output.name
        subprocess.run(["ditto", "--norsrc", "--noextattr", "-c", "-k", "--keepParent",
                        str(payload), str(archive_path)], check=True)
        with zipfile.ZipFile(archive_path) as archive:
            if archive.testzip() is not None:
                raise SystemExit("IPA archive failed its integrity check.")
            archived_info = plistlib.loads(archive.read("Payload/OfflineJoule.app/Info.plist"))
            executable = "Payload/OfflineJoule.app/" + archived_info["CFBundleExecutable"]
            if executable not in archive.namelist():
                raise SystemExit("IPA is missing its application executable.")
        archive_path.replace(output)

    print("Created:", output)
    print("Platform: iPhoneOS; architecture:", ", ".join(architectures))
    print("This IPA is unsigned. A sideloading tool must sign it before installation.")
    print("Packaging does not establish successful installation or runtime behavior.")


if __name__ == "__main__":
    main()
