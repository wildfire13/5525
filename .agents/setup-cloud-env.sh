#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_SCRIPT="$REPO_ROOT/.github/scripts/install_godot.py"

read -r VERSION SUFFIX SHA256 < <(
  python3 - "$INSTALL_SCRIPT" <<'PY'
import ast
import sys
from pathlib import Path

tree = ast.parse(Path(sys.argv[1]).read_text(encoding="utf-8"))
values = {}
for node in tree.body:
    if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name):
        name = node.targets[0].id
        if name in ("VERSION", "RELEASES"):
            values[name] = ast.literal_eval(node.value)
suffix, digest = values["RELEASES"]["Linux"]
print(values["VERSION"], suffix, digest)
PY
)

NAME="Godot_v${VERSION}_${SUFFIX}"
DEST="${HOME}/.local/opt/godot"
BIN_DIR="${HOME}/.local/bin"
EXECUTABLE="${DEST}/${NAME}"

mkdir -p "$DEST" "$BIN_DIR"

if [ ! -x "$EXECUTABLE" ]; then
  TMP_ZIP="$(mktemp /tmp/godot-XXXXXX.zip)"
  trap 'rm -f "$TMP_ZIP"' EXIT
  curl -fsSL "https://github.com/godotengine/godot/releases/download/${VERSION}/${NAME}.zip" -o "$TMP_ZIP"
  echo "${SHA256}  ${TMP_ZIP}" | sha256sum -c -
  python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$TMP_ZIP" "$DEST"
  chmod 0755 "$EXECUTABLE"
fi

ln -sfn "$EXECUTABLE" "${BIN_DIR}/godot"

if ! python3 -c 'import PIL' >/dev/null 2>&1; then
  python3 -m pip install --no-input --user Pillow
fi

# Ensure non-interactive bash shells (which source ~/.bashrc via BASH_ENV) receive PATH and GODOT_BIN.
sed -i '/case \$- in/,/esac/d' "${HOME}/.bashrc" 2>/dev/null || true
grep -qxF 'export PATH="$HOME/.local/bin:$PATH"' "${HOME}/.bashrc" || echo 'export PATH="$HOME/.local/bin:$PATH"' >> "${HOME}/.bashrc"
if grep -q '^export GODOT_BIN=' "${HOME}/.bashrc" 2>/dev/null; then
  sed -i "s|^export GODOT_BIN=.*|export GODOT_BIN=\"${EXECUTABLE}\"|" "${HOME}/.bashrc"
else
  echo "export GODOT_BIN=\"${EXECUTABLE}\"" >> "${HOME}/.bashrc"
fi

"${BIN_DIR}/godot" --version
