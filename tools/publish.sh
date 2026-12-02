#!/usr/bin/env bash
# Publishes /tmp/out (APK, AAB, build.log) to the builds-v2 branch of this repository.
set -euo pipefail
rm -rf /tmp/pubrepo && mkdir /tmp/pubrepo && cd /tmp/pubrepo
git init -q -b builds-v2
git config user.name "mastery-build"
git config user.email "build@users.noreply.github.com"
cp /tmp/out/* . 2>/dev/null || true
echo "commit ${GITHUB_SHA}" > BUILD_INFO.txt
git add -A
git commit -qm "build ${GITHUB_SHA}"
git remote add origin "https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"
git push -f origin builds-v2
