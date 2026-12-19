#!/usr/bin/env python3
"""Make cloud_firestore assign settings only when the host has not applied them.

The plugin writes FIRFirestore / FirebaseFirestore settings the first time it
creates an instance. Native presence can start Firestore before that first
plugin call. A second assignment then fails. This patch applies the host
settings first and skips the plugin assignment after that single apply.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

MARKER = "HILLA_FIRESTORE_SETTINGS_ONCE"

IOS_HELPER = r'''
// HILLA_FIRESTORE_SETTINGS_ONCE
#import <dlfcn.h>

static void HillaAssignFirestoreSettingsOnce(FIRFirestore *firestore,
                                             FIRFirestoreSettings *settings) {
  void (*apply)(void) =
      (void (*)(void))dlsym(RTLD_DEFAULT, "HillaApplyFirestoreSettingsIfNeeded");
  BOOL (*already)(void) =
      (BOOL (*)(void))dlsym(RTLD_DEFAULT, "HillaFirestoreSettingsAlreadyApplied");
  if (apply != NULL) {
    apply();
  }
  if (already != NULL && already()) {
    return;
  }
  firestore.settings = settings;
}

'''

ANDROID_HELPER = r'''
  // HILLA_FIRESTORE_SETTINGS_ONCE
  private static void assignFirestoreSettingsOnce(
      FirebaseFirestore firestore, FirebaseFirestoreSettings settings) {
    try {
      Class<?> host = Class.forName("com.hillaride.hilla_ride.HillaFirestoreSettings");
      host.getMethod("applyIfNeeded").invoke(null);
      Object applied = host.getMethod("alreadyApplied").invoke(null);
      if (Boolean.TRUE.equals(applied)) {
        return;
      }
    } catch (ClassNotFoundException ignored) {
      // Host helper is absent in plugin unit tests.
    } catch (ReflectiveOperationException error) {
      throw new RuntimeException(error);
    }
    firestore.setFirestoreSettings(settings);
  }

'''


def find_plugin_root(project: Path) -> Path:
    config_path = project / ".dart_tool" / "package_config.json"
    if not config_path.exists():
        raise SystemExit(f"missing {config_path}; run flutter pub get first")
    config = json.loads(config_path.read_text(encoding="utf-8"))
    for package in config.get("packages", []):
        if package.get("name") != "cloud_firestore":
            continue
        root_uri = package.get("rootUri", "")
        if root_uri.startswith("file:"):
            return Path(root_uri[5:]).resolve()
        return (config_path.parent / root_uri).resolve()
    raise SystemExit("cloud_firestore is not in package_config.json")


def patch_ios(path: Path) -> bool:
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        return False
    if "firestore.settings = settings;" not in text:
        raise SystemExit(f"{path} has no firestore.settings assignment")
    text = text.replace(
        "firestore.settings = settings;",
        "HillaAssignFirestoreSettingsOnce(firestore, settings);",
    )
    if "@import FirebaseFirestore;" in text:
        text = text.replace(
            "@import FirebaseFirestore;",
            "@import FirebaseFirestore;\n" + IOS_HELPER,
            1,
        )
    elif "#import <FirebaseFirestore/FirebaseFirestore.h>" in text:
        text = text.replace(
            "#import <FirebaseFirestore/FirebaseFirestore.h>",
            "#import <FirebaseFirestore/FirebaseFirestore.h>\n" + IOS_HELPER,
            1,
        )
    elif '#import "FLTFirebaseFirestoreReader.h"' in text:
        text = text.replace(
            '#import "FLTFirebaseFirestoreReader.h"',
            '#import "FLTFirebaseFirestoreReader.h"\n' + IOS_HELPER,
            1,
        )
    else:
        text = IOS_HELPER + text
    if text.count("firestore.settings = settings;") != 1:
        raise SystemExit(f"{path} must keep exactly one real settings assignment")
    if "HillaAssignFirestoreSettingsOnce(firestore, settings);" not in text:
        raise SystemExit(f"{path} did not replace the plugin settings assignment")
    path.write_text(text, encoding="utf-8")
    return True


def patch_android(path: Path) -> bool:
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        return False
    original = text
    text = text.replace(
        "firestore.setFirestoreSettings(getSettingsFromPigeon(pigeonApp));",
        "assignFirestoreSettingsOnce(firestore, getSettingsFromPigeon(pigeonApp));",
    )
    text = text.replace(
        "firestore.setFirestoreSettings(settings);",
        "assignFirestoreSettingsOnce(firestore, settings);",
    )
    if text == original:
        raise SystemExit(f"{path} has no setFirestoreSettings assignment")
    index = text.find("public class ")
    if index < 0:
        index = text.find("\nclass ")
        if index >= 0:
            index += 1
    if index < 0:
        raise SystemExit(f"{path} has no class declaration")
    brace = text.find("{", index)
    if brace < 0:
        raise SystemExit(f"{path} has no class body")
    text = text[: brace + 1] + "\n" + ANDROID_HELPER + text[brace + 1 :]
    path.write_text(text, encoding="utf-8")
    return True


def candidate_files(plugin_root: Path) -> list[tuple[str, Path]]:
    files: list[tuple[str, Path]] = []
    ios_plugin = (
        plugin_root
        / "ios"
        / "cloud_firestore"
        / "Sources"
        / "cloud_firestore"
        / "FLTFirebaseFirestorePlugin.m"
    )
    ios_reader = (
        plugin_root
        / "ios"
        / "cloud_firestore"
        / "Sources"
        / "cloud_firestore"
        / "FLTFirebaseFirestoreReader.m"
    )
    android_plugin = (
        plugin_root
        / "android"
        / "src"
        / "main"
        / "java"
        / "io"
        / "flutter"
        / "plugins"
        / "firebase"
        / "firestore"
        / "FlutterFirebaseFirestorePlugin.java"
    )
    android_codec = (
        plugin_root
        / "android"
        / "src"
        / "main"
        / "java"
        / "io"
        / "flutter"
        / "plugins"
        / "firebase"
        / "firestore"
        / "FlutterFirebaseFirestoreMessageCodec.java"
    )
    for kind, path in (
        ("ios", ios_plugin),
        ("ios", ios_reader),
        ("android", android_plugin),
        ("android", android_codec),
    ):
        if path.exists():
            files.append((kind, path))
    return files


def main() -> int:
    project = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    plugin_root = find_plugin_root(project)
    changed = 0
    found = candidate_files(plugin_root)
    if len(found) < 4:
        raise SystemExit(
            f"expected 4 cloud_firestore plugin files under {plugin_root}, found {len(found)}"
        )
    for kind, path in found:
        updated = patch_ios(path) if kind == "ios" else patch_android(path)
        print(f"{'patched' if updated else 'already patched'}: {path}")
        if updated:
            changed += 1
    print(f"cloud_firestore settings patch complete ({changed} files updated)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
