#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_SCRIPT="$REPO_ROOT/.github/scripts/install_godot.py"
PYTHON_BIN="${PYTHON_BIN:-python3}"

read -r VERSION SUFFIX SHA256 < <(
  "$PYTHON_BIN" - "$INSTALL_SCRIPT" <<'PY'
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

EXPECTED_VERSION_PREFIX="${VERSION/-/.}."
NAME="Godot_v${VERSION}_${SUFFIX}"
DEST="${HOME}/.local/opt/godot"
BIN_DIR="${HOME}/.local/bin"
EXECUTABLE="${DEST}/${NAME}"
ARCHIVE_SHA_FILE="${EXECUTABLE}.archive-sha256"
BIN_SHA_FILE="${EXECUTABLE}.sha256"

mkdir -p "$DEST" "$BIN_DIR"

verify_godot_binary() {
  local bin_path="$1"
  local actual_version=""

  if [ ! -x "$bin_path" ]; then
    echo "Godot verification: executable missing or not executable: $bin_path" >&2
    return 1
  fi

  if [ ! -f "$ARCHIVE_SHA_FILE" ] || [ "$(cat "$ARCHIVE_SHA_FILE")" != "$SHA256" ]; then
    echo "Godot verification: archive SHA-256 metadata missing or mismatched for $bin_path" >&2
    return 1
  fi

  if [ ! -f "$BIN_SHA_FILE" ] || ! (cd "$DEST" && sha256sum -c "$(basename "$BIN_SHA_FILE")" >/dev/null 2>&1); then
    echo "Godot verification: binary SHA-256 check failed for $bin_path" >&2
    return 1
  fi

  if ! actual_version="$("$bin_path" --version 2>&1)"; then
    echo "Godot verification: failed to run --version on $bin_path: $actual_version" >&2
    return 1
  fi

  case "$actual_version" in
    "${EXPECTED_VERSION_PREFIX}"*)
      return 0
      ;;
    *)
      echo "Godot verification: version mismatch (expected prefix '${EXPECTED_VERSION_PREFIX}', got '${actual_version}')" >&2
      return 1
      ;;
  esac
}

install_godot_binary() {
  local tmp_zip
  tmp_zip="$(mktemp /tmp/godot-XXXXXX.zip)"
  trap 'rm -f "${tmp_zip:-}"' RETURN

  rm -f "$EXECUTABLE" "$ARCHIVE_SHA_FILE" "$BIN_SHA_FILE"
  curl -fsSL "https://github.com/godotengine/godot/releases/download/${VERSION}/${NAME}.zip" -o "$tmp_zip"
  echo "${SHA256}  ${tmp_zip}" | sha256sum -c -
  "$PYTHON_BIN" -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$tmp_zip" "$DEST"
  chmod 0755 "$EXECUTABLE"
  printf '%s\n' "$SHA256" > "$ARCHIVE_SHA_FILE"
  (cd "$DEST" && sha256sum "$NAME" > "$(basename "$BIN_SHA_FILE")")
}

if [ -e "$EXECUTABLE" ]; then
  if verify_godot_binary "$EXECUTABLE"; then
    echo "Reusing verified Godot binary: $EXECUTABLE"
  else
    echo "WARNING: Existing Godot binary at $EXECUTABLE failed verification; re-downloading verified release ${VERSION}." >&2
    install_godot_binary
    if ! verify_godot_binary "$EXECUTABLE"; then
      echo "ERROR: Newly installed Godot binary failed verification." >&2
      exit 1
    fi
  fi
else
  install_godot_binary
  if ! verify_godot_binary "$EXECUTABLE"; then
    echo "ERROR: Newly installed Godot binary failed verification." >&2
    exit 1
  fi
fi

ln -sfn "$EXECUTABLE" "${BIN_DIR}/godot"

if ! "$PYTHON_BIN" -c 'import PIL' >/dev/null 2>&1; then
  echo "Pillow (PIL) not found; installing via pip..." >&2
  if ! "$PYTHON_BIN" -m pip install --no-input --user Pillow; then
    echo "ERROR: Failed to install Pillow (PIL) with ${PYTHON_BIN}." >&2
    exit 1
  fi
  if ! "$PYTHON_BIN" -c 'import PIL' >/dev/null 2>&1; then
    echo "ERROR: Pillow (PIL) still cannot be imported after installation with ${PYTHON_BIN}." >&2
    exit 1
  fi
fi

# Prepend/update a dedicated managed block at the top of ~/.bashrc (before any
# interactive-only early return guard) without deleting or altering existing
# shell configuration.
"$PYTHON_BIN" - "${HOME}/.bashrc" "$NAME" <<'PY'
import sys
from pathlib import Path

bashrc = Path(sys.argv[1])
godot_name = sys.argv[2]

START = "# >>> 5525-cloud-env >>>"
END = "# <<< 5525-cloud-env <<<"
BLOCK = "\n".join([
    START,
    'case ":$PATH:" in',
    '  *":$HOME/.local/bin:"*) ;;',
    '  *) export PATH="$HOME/.local/bin:$PATH" ;;',
    'esac',
    f'export GODOT_BIN="$HOME/.local/opt/godot/{godot_name}"',
    END,
])

existing = bashrc.read_text(encoding="utf-8") if bashrc.exists() else ""
lines = existing.splitlines(keepends=True)

start_idx = next((i for i, l in enumerate(lines) if l.rstrip("\r\n") == START), None)
end_idx = None
if start_idx is not None:
    end_idx = next((i for i in range(start_idx + 1, len(lines)) if lines[i].rstrip("\r\n") == END), None)

if start_idx is not None and end_idx is not None:
    after = lines[end_idx + 1:]
    if start_idx == 0 and after and after[0].strip() == "":
        after = after[1:]
    cleaned = lines[:start_idx] + after
else:
    cleaned = lines

rest = "".join(cleaned)
if rest:
    new_content = BLOCK + "\n\n" + rest
    if not new_content.endswith("\n"):
        new_content += "\n"
else:
    new_content = BLOCK + "\n"

bashrc.write_text(new_content, encoding="utf-8")
PY

"${BIN_DIR}/godot" --version
