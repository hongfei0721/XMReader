#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$repo_dir/build"
task_dir="$(mktemp -d "$repo_dir/build/validate.XXXXXX")"
trap 'rm -rf "$task_dir"' EXIT

python3 "$repo_dir/scripts/validate_repository.py"

case "$(uname -s)" in
  Darwin)
    platform_flags=(-D_DARWIN_C_SOURCE)
    ;;
  *)
    platform_flags=(-D_GNU_SOURCE -D_FILE_OFFSET_BITS=64)
    ;;
esac

mkdir -p "$task_dir/objects"
libmobi_sources=(
  buffer.c
  compression.c
  debug.c
  index.c
  memory.c
  meta.c
  opf.c
  parse_rawml.c
  read.c
  structure.c
  util.c
  xmlwriter.c
)
for name in "${libmobi_sources[@]}"; do
  source="$repo_dir/XMReader/Vendor/libmobi/$name"
  object="$task_dir/objects/$(basename "${source%.c}").o"
  cc -std=c99 "${platform_flags[@]}" -DUSE_XMLWRITER=1 \
    -Wall -Wextra -Werror \
    -Wno-unused-parameter -Wno-unused-function -Wno-unused-but-set-variable \
    -I "$repo_dir/XMReader/Vendor/libmobi" \
    -c "$source" -o "$object"
done

cc -std=c99 "${platform_flags[@]}" -DUSE_XMLWRITER=1 \
  -I "$repo_dir/XMReader/Vendor/libmobi" \
  "$repo_dir/scripts/libmobi_smoke.c" "$task_dir"/objects/*.o \
  -lz -o "$task_dir/libmobi-smoke"

"$task_dir/libmobi-smoke" "$repo_dir/Tests/Fixtures/sample-ncx.mobi" --expect-ncx
"$task_dir/libmobi-smoke" "$repo_dir/Tests/Fixtures/sample-unicode-huffdic.mobi"
"$task_dir/libmobi-smoke" "$repo_dir/Tests/Fixtures/sample-unicode-uncompressed.mobi"
"$task_dir/libmobi-smoke" "$repo_dir/Tests/Fixtures/sample-drm-v1.mobi" --expect-encrypted

echo "PASS all portable validations"
