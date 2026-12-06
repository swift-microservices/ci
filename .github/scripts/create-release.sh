#!/bin/bash
## Copyright (c) 2026 Zaid Rahhawi
## SPDX-License-Identifier: MIT
## See LICENSE for license information.

# Releases the next minor or patch version of the repository at COMMIT: 🆕 semver/minor when any
# pull request merged into DEFAULT_BRANCH since the latest release carries it, 🔨 semver/patch when
# only those or semver/none do. Releases nothing when none needs a release, and fails on
# ⚠️ semver/major, which is released by hand. The notes are GitHub's generated ones, grouped by
# .github/release.yml.
#
# Environment:
# - GH_TOKEN: reads pull requests and writes releases.
# - COMMIT: the full SHA to release.
# - DEFAULT_BRANCH: the branch the pull requests merged into.
# - GITHUB_REPOSITORY: set by GitHub Actions.

set -euo pipefail

if [[ ! "$COMMIT" =~ ^[0-9a-f]{40}$ ]]; then
  echo "::error::COMMIT must be a full commit SHA, not '$COMMIT'."
  exit 1
fi
if [[ -z "$DEFAULT_BRANCH" ]]; then
  echo "::error::DEFAULT_BRANCH must name the branch the pull requests merged into."
  exit 1
fi

if ! latest=$(gh release view --repo "$GITHUB_REPOSITORY" --json tagName,publishedAt \
  --jq '"\(.tagName) \(.publishedAt)"'); then
  echo "::error::$GITHUB_REPOSITORY has no release to follow; create its first one by hand."
  exit 1
fi
read -r latest_tag published_at <<< "$latest"
if [[ ! "$latest_tag" =~ ^(v?)([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
  echo "::error::The latest release, $latest_tag, isn't a version such as 1.2.3 or v1.2.3."
  exit 1
fi
prefix="${BASH_REMATCH[1]}"
major="${BASH_REMATCH[2]}"
minor="${BASH_REMATCH[3]}"
patch="${BASH_REMATCH[4]}"
echo "Latest release: $latest_tag, published $published_at"

if ! merged=$(gh pr list --repo "$GITHUB_REPOSITORY" --state merged --base "$DEFAULT_BRANCH" \
  --search "merged:>$published_at" --limit 1000 --json number,labels \
  --jq '.[] | "\(.number)\t\([.labels[].name] | join(", "))"'); then
  echo "::error::Couldn't list the merged pull requests; the job needs pull-requests: read."
  exit 1
fi

bump="none"
while IFS=$'\t' read -r number labels; do
  if [[ -z "$number" ]]; then
    continue
  fi
  echo "#$number: $labels"
  if [[ "$labels" == *"semver/major"* ]]; then
    echo "::error::#$number is labelled ⚠️ semver/major; release a major version by hand."
    exit 1
  elif [[ "$labels" == *"semver/minor"* ]]; then
    bump="minor"
  elif [[ "$labels" == *"semver/patch"* && "$bump" == "none" ]]; then
    bump="patch"
  fi
done <<< "$merged"

case "$bump" in
  minor) tag="$prefix$major.$((minor + 1)).0" ;;
  patch) tag="$prefix$major.$minor.$((patch + 1))" ;;
  *)
    echo "No pull request merged since $latest_tag needs a release."
    exit 0
    ;;
esac

notes=$(gh api "repos/$GITHUB_REPOSITORY/releases/generate-notes" \
  -f tag_name="$tag" -f target_commitish="$COMMIT" -f previous_tag_name="$latest_tag" --jq .body)
gh release create "$tag" --repo "$GITHUB_REPOSITORY" --target "$COMMIT" --title "$tag" \
  --notes "$notes"
echo "Released $tag ($bump) at ${COMMIT::7}"
