#!/usr/bin/env bash
# Put the embedding model vector search uses into vindor-server/priv/model/blink-8M/.
# blink-8M is an MIT-licensed Model2Vec static model: a WordPiece tokenizer and
# one table of vectors (30 MB). Pinned to a Hugging Face revision and checked
# against a sha256. If vindor-atproto is checked out next door and already has
# the files, they are copied from there instead of downloaded.
set -euo pipefail
cd "$(dirname "$0")/.."

repo=minishlab/blink-8M
rev=593ed556e9a417e80b3b251a28ba8f412bed026e
dir=vindor-server/priv/model/blink-8M
local_copy="${VINDOR_LEGACY_REPO:-$HOME/github/vindor/atproto}/priv/model/blink-8M"

files=(
  "model.safetensors e10d60e7e4b2cbaafaf3282f1eec108b597047f8013088f77178aa2ef0055866"
  "tokenizer.json 87dc695b5052b2bddc9dbe396fa4e3bbe28c557f2c8c7374476f183f54f9edfc"
)

mkdir -p "$dir"
for row in "${files[@]}"; do
  read -r file sha <<<"$row"
  target="$dir/$file"
  if [ -f "$target" ] && echo "$sha  $target" | sha256sum -c --status; then
    continue
  fi
  if [ -f "$local_copy/$file" ]; then
    echo "fetch-model: copying $file from $local_copy"
    cp "$local_copy/$file" "$target.part"
  else
    echo "fetch-model: downloading $file"
    curl -sfL "https://huggingface.co/$repo/resolve/$rev/$file" -o "$target.part"
  fi
  mv "$target.part" "$target"
  echo "$sha  $target" | sha256sum -c --status || {
    echo "fetch-model: $target does not match its sha256" >&2
    exit 1
  }
done
echo "fetch-model: blink-8M is in $dir"
