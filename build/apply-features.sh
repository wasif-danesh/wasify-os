#!/usr/bin/env bash
# Apply an image's features, in the order of images/<image>.features (docs/plan.md "Features").
# For each feature: copy its files/ into the image root, then run its build.sh.
# Runs inside the image build, with the repo mounted read-only.
#
#   build/apply-features.sh server
set -euo pipefail

image="${1:?usage: apply-features.sh <image>}"
ctx="$(cd "$(dirname "$0")/.." && pwd)"
list="$ctx/images/$image.features"
[ -f "$list" ] || { echo "no feature list: $list" >&2; exit 1; }

export WASIFY_IMAGE="$image" WASIFY_CTX="$ctx"
applied=()

while IFS= read -r line || [ -n "$line" ]; do
  name="${line%%#*}"                 # drop comments
  name="$(echo "$name" | tr -d '[:space:]')"
  [ -n "$name" ] || continue
  dir="$ctx/features/$name"
  [ -d "$dir" ] || { echo "unknown feature: $name (in $list)" >&2; exit 1; }
  echo "==> feature: $name"
  if [ -d "$dir/files" ]; then
    # copy contents, not ownership: files in the repo belong to whoever checked it out
    cp -r --preserve=mode,timestamps "$dir/files/." /
  fi
  if [ -f "$dir/build.sh" ]; then
    bash "$dir/build.sh"
  fi
  applied+=("$name")
done < "$list"

# What this image was built with, for `cat /usr/lib/wasify/features` on a running machine.
mkdir -p /usr/lib/wasify
printf '%s\n' "${applied[@]}" > /usr/lib/wasify/features
echo "$image" > /usr/lib/wasify/image

# Leave nothing behind in /var or /tmp (bootc container lint checks /var).
dnf5 clean all
rm -rf /var/cache/libdnf5 /var/lib/dnf /var/log/dnf5.log* /var/cache/ldconfig/aux-cache /run/dnf /tmp/* /var/tmp/*
echo "==> applied ${#applied[@]} features to $image: ${applied[*]}"
