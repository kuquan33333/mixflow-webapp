#!/usr/bin/env python3
"""Local preflight for KhoiChat. Runs on Linux and on the Codemagic Mac.

Checks file presence, YAML structure, asset JSON, icon sizes, and a few
recurring iOS build-error classes. It cannot compile Swift for iOS; only
the Codemagic Xcode build proves that.
"""
import json
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
errors = []


def check(condition, message):
    print(("OK   " if condition else "FAIL ") + message)
    if not condition:
        errors.append(message)


def png_size(path):
    with open(path, "rb") as f:
        header = f.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    width, height = struct.unpack(">II", header[16:24])
    return width, height


required = [
    "project.yml",
    "codemagic.yaml",
    ".github/workflows/build-ipa.yml",
    "KhoiChat/KhoiChatApp.swift",
    "KhoiChat/ContentView.swift",
    "KhoiChat/WebViewController.swift",
    "KhoiChat/SettingsView.swift",
    "KhoiChat/DiagnosticsLog.swift",
    "KhoiChat/LightMode.js",
    "KhoiChat/Assets.xcassets/Contents.json",
    "KhoiChat/Assets.xcassets/AppIcon.appiconset/Contents.json",
    "KhoiChat/Assets.xcassets/AppIcon.appiconset/AppIcon1024.png",
]
for rel in required:
    check(os.path.isfile(os.path.join(ROOT, rel)), f"exists {rel}")

# YAML parse + structure (PyYAML is present on Linux here and on Codemagic
# macOS images via python3; if missing, fall back to a text sanity check).
try:
    import yaml

    for rel in ("project.yml", "codemagic.yaml",
                ".github/workflows/build-ipa.yml"):
        with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
            data = yaml.safe_load(f)
        check(isinstance(data, dict), f"{rel} parses as a mapping")

    with open(os.path.join(ROOT, "project.yml"), encoding="utf-8") as f:
        project = yaml.safe_load(f)
    target = project["targets"]["KhoiChat"]
    check(target["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"]
          == "com.anhkhoi.khoichat", "bundle id is com.anhkhoi.khoichat")
    check(str(project["options"]["deploymentTarget"]["iOS"]) == "16.0",
          "deployment target iOS 16.0")

    with open(os.path.join(ROOT, "codemagic.yaml"), encoding="utf-8") as f:
        codemagic = yaml.safe_load(f)
    workflow = codemagic["workflows"]["khoi-chat-ios-ipa-unsigned"]
    check(workflow["triggering"]["events"] == [],
          "Codemagic workflow is manual-only")
    check("build/KhoiChat-unsigned.ipa" in workflow["artifacts"],
          "IPA artifact path declared")

    with open(os.path.join(ROOT, ".github/workflows/build-ipa.yml"),
              encoding="utf-8") as f:
        actions_text = f.read()
        actions = yaml.safe_load(actions_text)
    # PyYAML (YAML 1.1) parses the bare key `on:` as boolean True.
    triggers = actions.get("on", actions.get(True, {}))
    check("workflow_dispatch" in triggers,
          "GitHub Actions workflow can run manually")
    check("actions/upload-artifact@v4" in actions_text,
          "GitHub Actions uploads the IPA artifact")
    # `producer | head` under `set -o pipefail` can fail the whole step
    # with SIGPIPE after the IPA is already packaged.
    for rel, text in (("codemagic.yaml",
                       open(os.path.join(ROOT, "codemagic.yaml"),
                            encoding="utf-8").read()),
                      (".github/workflows/build-ipa.yml", actions_text)):
        check("| head" not in text, f"{rel} has no pipefail/SIGPIPE trap")
except ImportError:
    print("WARN PyYAML missing, YAML structure checks skipped")

# Asset catalog JSON + icon dimensions.
icon_dir = os.path.join(
    ROOT, "KhoiChat/Assets.xcassets/AppIcon.appiconset")
with open(os.path.join(icon_dir, "Contents.json"), encoding="utf-8") as f:
    catalog = json.load(f)
for entry in catalog["images"]:
    path = os.path.join(icon_dir, entry["filename"])
    if not os.path.isfile(path):
        check(False, f"icon file {entry['filename']}")
        continue
    pt = float(entry["size"].split("x")[0])
    scale = int(entry["scale"].rstrip("x"))
    expected = int(round(pt * scale))
    check(png_size(path) == (expected, expected),
          f"icon {entry['filename']} is {expected}x{expected}")

for rel in ("KhoiChat/Assets.xcassets/Contents.json",
            "KhoiChat/Assets.xcassets/AccentColor.colorset/Contents.json",
            "KhoiChat/Assets.xcassets/LaunchBackground.colorset/Contents.json"):
    try:
        with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
            json.load(f)
        check(True, f"{rel} parses as JSON")
    except Exception as exc:  # noqa: BLE001
        check(False, f"{rel} parses as JSON ({exc})")

# Source sweeps for known error classes.
swift_sources = ""
for name in ("KhoiChatApp.swift", "ContentView.swift",
             "WebViewController.swift", "SettingsView.swift",
             "DiagnosticsLog.swift"):
    with open(os.path.join(ROOT, "KhoiChat", name), encoding="utf-8") as f:
        swift_sources += f.read()

check("backend-api" not in swift_sources,
      "no unofficial ChatGPT backend-api usage")
check("chatgpt.com" in swift_sources, "loads official chatgpt.com")
for token in ("WKWebView", "WKDownloadDelegate",
              "webViewWebContentProcessDidTerminate",
              "requestMediaCapturePermissionFor",
              "SettingsView", "DownloadsView", "DiagnosticsView",
              "BiometricAuth", "OnboardingView", "DiagnosticsLog",
              "webcontent_terminated", "memory_warning",
              "var visibleTurns", "enum DisplayMode",
              "customUserAgent", "desktopMobileUI"):
    check(token in swift_sources, f"source contains {token}")

with open(os.path.join(ROOT, "KhoiChat/LightMode.js"),
          encoding="utf-8") as f:
    js = f.read()
with open(os.path.join(icon_dir, "AppIcon1024.png"), "rb") as f:
    ihdr = f.read(33)
check(ihdr[25] == 2, "AppIcon1024 has no alpha channel (RGB)")

check("messageHandlers.khoiChat" in js, "JS bridge name matches Swift")
check("__khoiChatRestoreScroll" in js
      and "__khoiChatRestoreScroll" in swift_sources,
      "scroll restore uses the inner ChatGPT container")
with open(os.path.join(ROOT, "project.yml"), encoding="utf-8") as f:
    project_text = f.read()
check("NSFaceIDUsageDescription" in project_text,
      "Face ID usage description present")
check('"0.3.0"' in project_text, "version is 0.3.0")
check("jserror" in js, "JS error reporting wired")
check("fetch(" not in js and "XMLHttpRequest" not in js,
      "light-mode script makes no network calls")

if errors:
    print(f"\nPREFLIGHT FAILED: {len(errors)} problem(s)")
    sys.exit(1)
print("\nPREFLIGHT OK")
