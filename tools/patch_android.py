"""Patch the freshly generated Android project for the Mastery app."""
import glob
import os
import re
import shutil
import sys

APP = os.path.join("android", "app")
MAIN = os.path.join(APP, "src", "main")
RES = os.path.join(MAIN, "res")


def patch_min_sdk():
    # firebase_messaging needs minSdk >= 23; we use 24.
    done = False
    for name in ("build.gradle.kts", "build.gradle"):
        path = os.path.join(APP, name)
        if not os.path.exists(path):
            continue
        s = open(path).read()
        s = re.sub(r"minSdk(?:Version)?\s*=?\s*flutter\.minSdkVersion", "minSdk = 24", s)
        s = re.sub(
            r"minSdk(?:Version)?\s*=?\s*(\d+)",
            lambda m: "minSdk = %d" % max(int(m.group(1)), 24),
            s,
        )
        open(path, "w").write(s)
        print("minSdk lines in", path, [l.strip() for l in s.splitlines() if "minSdk" in l])
        done = True
    if not done:
        sys.exit("android/app/build.gradle(.kts) not found")


def copy_resources():
    for d in glob.glob(os.path.join(RES, "values-night")) + glob.glob(os.path.join(RES, "drawable-*")):
        shutil.rmtree(d, ignore_errors=True)  # template launch backgrounds (white)
    shutil.copy(os.path.join("tools", "android", "AndroidManifest.xml"), os.path.join(MAIN, "AndroidManifest.xml"))
    shutil.copytree(os.path.join("tools", "android", "res"), RES, dirs_exist_ok=True)
    print("manifest + resources copied")


def enable_firebase_if_configured():
    """Push notifications: drop firebase/google-services.json into the repo and rebuild."""
    src = os.path.join("firebase", "google-services.json")
    if not os.path.exists(src):
        print("firebase/google-services.json not found -> push notifications stay disabled in this build")
        return
    shutil.copy(src, os.path.join(APP, "google-services.json"))
    plugin_id = "com.google.gms.google-services"

    for name in ("settings.gradle.kts", "settings.gradle"):
        path = os.path.join("android", name)
        if not os.path.exists(path):
            continue
        kts = name.endswith(".kts")
        lines = open(path).read().splitlines()
        out, added = [], False
        for line in lines:
            out.append(line)
            if not added and "com.android.application" in line:
                indent = re.match(r"\s*", line).group(0)
                out.append(
                    indent + ('id("%s") version "4.4.2" apply false' % plugin_id if kts
                              else 'id "%s" version "4.4.2" apply false' % plugin_id)
                )
                added = True
        if not added:
            sys.exit("could not add google-services plugin to " + path)
        open(path, "w").write("\n".join(out) + "\n")
        print("google-services plugin declared in", path)
        break

    for name in ("build.gradle.kts", "build.gradle"):
        path = os.path.join(APP, name)
        if not os.path.exists(path):
            continue
        kts = name.endswith(".kts")
        lines = open(path).read().splitlines()
        out, added = [], False
        for line in lines:
            out.append(line)
            if not added and "dev.flutter.flutter-gradle-plugin" in line:
                indent = re.match(r"\s*", line).group(0)
                out.append(indent + ('id("%s")' % plugin_id if kts else 'id "%s"' % plugin_id))
                added = True
        if not added:
            sys.exit("could not apply google-services plugin in " + path)
        open(path, "w").write("\n".join(out) + "\n")
        print("google-services plugin applied in", path)
        break


if __name__ == "__main__":
    patch_min_sdk()
    copy_resources()
    enable_firebase_if_configured()
