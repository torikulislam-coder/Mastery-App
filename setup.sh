#!/usr/bin/env bash
# Mastery app: generate the Android project, restore our sources, apply patches.
set -euo pipefail

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cp -R lib "$TMP_DIR/lib"
cp pubspec.yaml "$TMP_DIR/pubspec.yaml"

# Application id = bd.com.mastery  (permanent once uploaded to Google Play)
flutter create --org bd.com --project-name mastery --platforms=android --no-pub .

rm -rf lib
cp -R "$TMP_DIR/lib" lib
cp "$TMP_DIR/pubspec.yaml" pubspec.yaml
rm -rf test

# Manifest, themes, splash colour, notification icon, launcher icons, minSdk, optional Firebase.
python3 tools/patch_android.py

# Add Google's AndroidX, Maven Central, and Flutter engine/embedding Maven repositories.
python3 - <<'PY'
from pathlib import Path

def matching_brace(source, opening):
    depth = 0
    for i in range(opening, len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return i
    raise RuntimeError("Unbalanced Gradle settings braces")

for path in (Path("android/settings.gradle.kts"), Path("android/settings.gradle")):
    if not path.exists():
        continue
    source = path.read_text()
    kts = path.name.endswith(".kts")
    flutter_repo = (
        'maven { url = uri("https://storage.googleapis.com/download.flutter.io") }'
        if kts else
        'maven { url "https://storage.googleapis.com/download.flutter.io" }'
    )
    marker = "dependencyResolutionManagement"
    if marker not in source:
        source += f"""
dependencyResolutionManagement {{
    repositoriesMode.set(RepositoriesMode.PREFER_SETTINGS)
    repositories {{
        google()
        mavenCentral()
        {flutter_repo}
    }}
}}
"""
    else:
        block_open = source.find("{", source.find(marker))
        block_close = matching_brace(source, block_open)
        block = source[block_open + 1:block_close]
        repo_marker = "repositories"
        repo_pos = block.find(repo_marker)
        if repo_pos < 0:
            addition = f"""
    repositories {{
        google()
        mavenCentral()
        {flutter_repo}
    }}
"""
            source = source[:block_close] + addition + source[block_close:]
        else:
            repo_open = source.find("{", block_open + 1 + repo_pos)
            repo_close = matching_brace(source, repo_open)
            body = source[repo_open + 1:repo_close]
            additions = []
            if "google()" not in body:
                additions.append("        google()")
            if "mavenCentral()" not in body:
                additions.append("        mavenCentral()")
            if "storage.googleapis.com/download.flutter.io" not in body:
                additions.append("        " + flutter_repo)
            if additions:
                source = source[:repo_open + 1] + "\n" + "\n".join(additions) + source[repo_open + 1:]
    path.write_text(source)
    print(f"Configured Android Maven repositories in {path}")
    break
else:
    raise SystemExit("Android settings.gradle(.kts) was not generated")
PY

# The current Android Gradle Lint parser crashes inside url_launcher_android.
# Skip only Lint tasks; the APK is still compiled and packaged normally.
if [ -f android/build.gradle.kts ]; then
  cat >> android/build.gradle.kts <<'GRADLE'
subprojects {
    tasks.configureEach {
        if (name.startsWith("lint")) {
            enabled = false
        }
    }
}
GRADLE
elif [ -f android/build.gradle ]; then
  cat >> android/build.gradle <<'GRADLE'
subprojects {
    tasks.configureEach { task ->
        if (task.name.startsWith('lint')) {
            task.enabled = false
        }
    }
}
GRADLE
else
  echo "Android root Gradle build file not found." >&2
  exit 1
fi

flutter pub get

# flutter_inappwebview_android 1.1.3 still references the deprecated
# proguard-android.txt default file; current Android Gradle requires the
# optimise variant. Patch the downloaded pub-cache copy for this build.
python3 - <<'PY'
import os
from pathlib import Path

pub_cache = Path(os.environ.get("PUB_CACHE", str(Path.home() / ".pub-cache")))
for gradle_file in pub_cache.glob(
    "hosted/pub.dev/flutter_inappwebview_android-*/android/build.gradle"
):
    source = gradle_file.read_text()
    source = source.replace(
        "getDefaultProguardFile('proguard-android.txt')",
        "getDefaultProguardFile('proguard-android-optimize.txt')",
    )
    source = source.replace(
        'getDefaultProguardFile("proguard-android.txt")',
        'getDefaultProguardFile("proguard-android-optimize.txt")',
    )
    gradle_file.write_text(source)
    print(f"Patched Android Gradle ProGuard config: {gradle_file}")
PY

echo "Setup complete: Android project is ready."
