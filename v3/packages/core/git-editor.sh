if [[ $# != 1 || ! -f "$1" ]]; then
  echo 'nvim-git-editor: expected one Git editor file' >&2
  exit 1
fi

address=${NVIM_EDITOR_ADDR:-${NVIM:-}}
if [[ -z "$address" ]]; then
  echo 'nvim-git-editor: start the Git command from the opted-in Neovim' >&2
  exit 1
fi

set -e
target=$1
scratch=$(mktemp -d "${TMPDIR:-/tmp}/nvim-git-editor.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
draft=$scratch/${target##*/}
cat -- "$target" > "$draft"

# Encode the path as bytes so neither the shell nor Ex can interpret its contents.
hex=$(printf %s "$draft" | od -An -v -tx1 | tr -d '[:space:]')
nvr --nostart --servername "$address" \
  -cc "lua require('v3-git-editor').open('$hex')" \
  -c "lua require('v3-git-editor').attach('$hex')" \
  --remote-wait "$draft"

# BufDelete alone is reported as success by nvr. Only an explicit accept
# may copy the draft back, including when the original message is nonempty.
if [[ ! -f "$scratch/.accepted" ]]; then
  echo 'nvim-git-editor: draft closed without acceptance' >&2
  exit 1
fi
cat -- "$draft" > "$target"
