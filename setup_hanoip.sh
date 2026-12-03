#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROM_DIR="$PWD"
DO_SYNC=0
APPLY_LOWRAM=0
DO_AUTH=0
NO_KEYS=0
GH_USER="${GH_USER:-x-access-token}"

for arg in "$@"; do
  case "$arg" in
    --sync) DO_SYNC=1 ;;
    --lowram) APPLY_LOWRAM=1 ;;
    --auth) DO_AUTH=1 ;;
    --no-keys) NO_KEYS=1 ;;
    --help|-h)
      echo "Usage: $0 [ROM_DIR] [--sync] [--lowram] [--auth] [--no-keys]"
      echo "  ROM_DIR     Path to repo root (default: current directory)"
      echo "  --sync      Run repo sync after installing local_manifests/hanoip.xml"
      echo "  --lowram    Apply build/soong 11GB low-RAM tuning patch"
      echo "  --auth      Store GitHub Fine-grained PAT in ~/.git-credentials (uses GH_TOKEN or prompts)"
      echo "  --no-keys   Install manifest without private vendor/infinity-priv/keys project"
      exit 0
      ;;
    -*)
      echo "ERROR: Unknown option: $arg" >&2
      exit 1
      ;;
    *)
      ROM_DIR="$arg"
      ;;
  esac
done

configure_git_pat() {
  local token="$1"
  local cred_file="${HOME}/.git-credentials"
  local tmp_file
  (
    umask 077
    touch "$cred_file"
    chmod 600 "$cred_file"
    tmp_file="$(mktemp "${cred_file}.XXXXXX")"
    grep -vE "^https://[^/]*@github\.com/?$" "$cred_file" > "$tmp_file" || true
    printf "https://%s:%s@github.com\n" "$GH_USER" "$token" >> "$tmp_file"
    mv "$tmp_file" "$cred_file"
    chmod 600 "$cred_file"
  )
  git config --global credential.helper store
  echo "==> Stored GitHub PAT in ~/.git-credentials (chmod 600)."
}

if [[ -n "${GH_TOKEN:-}" ]]; then
  configure_git_pat "$GH_TOKEN"
elif [[ "$DO_AUTH" -eq 1 ]]; then
  if [[ -t 0 ]]; then
    printf "GitHub Fine-grained PAT (input hidden): "
    read -r -s INPUT_TOKEN
    echo
    if [[ -z "$INPUT_TOKEN" ]]; then
      echo "ERROR: Empty token provided." >&2
      exit 1
    fi
    configure_git_pat "$INPUT_TOKEN"
    unset INPUT_TOKEN
  else
    echo "ERROR: --auth requires GH_TOKEN env var when stdin is not a TTY." >&2
    exit 1
  fi
fi

if [[ ! -d "$ROM_DIR/.repo" ]]; then
  if [[ "$DO_AUTH" -eq 1 ]]; then
    exit 0
  fi
  echo "ERROR: $ROM_DIR does not look like a repo workspace (.repo missing)." >&2
  exit 1
fi

echo "==> Installing local_manifests/hanoip.xml into $ROM_DIR/.repo/local_manifests/"
mkdir -p "$ROM_DIR/.repo/local_manifests"
if [[ "$NO_KEYS" -eq 1 ]]; then
  grep -v "vendor_infinity-priv_keys" "$SCRIPT_DIR/local_manifests/hanoip.xml" > "$ROM_DIR/.repo/local_manifests/hanoip.xml"
else
  cp "$SCRIPT_DIR/local_manifests/hanoip.xml" "$ROM_DIR/.repo/local_manifests/hanoip.xml"
fi

if [[ -n "$(git -C "$ROM_DIR/.repo/manifests" status -s)" ]]; then
  echo "==> Cleaning manual edits in .repo/manifests..."
  git -C "$ROM_DIR/.repo/manifests" checkout -- .
fi

if [[ "$DO_SYNC" -eq 1 ]]; then
  if [[ "$NO_KEYS" -eq 0 && -z "${GH_TOKEN:-}" ]] && ! grep -q "@github.com" "${HOME}/.git-credentials" 2>/dev/null; then
    if [[ -t 0 ]]; then
      printf "GitHub Fine-grained PAT for vendor_infinity-priv_keys (Enter to skip): "
      read -r -s INPUT_TOKEN
      echo
      if [[ -n "$INPUT_TOKEN" ]]; then
        configure_git_pat "$INPUT_TOKEN"
      fi
      unset INPUT_TOKEN
    fi
  fi
  echo "==> Syncing repositories..."
  (cd "$ROM_DIR" && repo sync -c -j4 --no-clone-bundle --no-tags --force-sync)
fi

if [[ -d "$ROM_DIR/vendor/infinity-priv/keys" ]]; then
  chmod 600 "$ROM_DIR/vendor/infinity-priv/keys/"*.pk8 2>/dev/null || true
fi

SETTINGS_DIR="$ROM_DIR/packages/apps/Settings"
SETTINGS_PATCH="$SCRIPT_DIR/patches/0001-settings-dt2w-rro.patch"
if [[ -d "$SETTINGS_DIR" && -s "$SETTINGS_PATCH" ]]; then
  if git -C "$SETTINGS_DIR" log -n 20 --oneline | grep -qF "Settings: Allow RRO hiding Moto-managed wake/gesture entries"; then
    echo "==> packages/apps/Settings already has DT2W/RRO patch; skipping."
  elif git -C "$SETTINGS_DIR" apply --check "$SETTINGS_PATCH" 2>/dev/null; then
    echo "==> Applying 0001-settings-dt2w-rro.patch to packages/apps/Settings..."
    git -C "$SETTINGS_DIR" am "$SETTINGS_PATCH"
  else
    echo "WARNING: 0001-settings-dt2w-rro.patch did not apply cleanly (maybe already present or upstream changed)." >&2
  fi
fi

if [[ "$APPLY_LOWRAM" -eq 1 ]]; then
  SOONG_DIR="$ROM_DIR/build/soong"
  SOONG_PATCH="$SCRIPT_DIR/patches/0002-soong-lowram-11gb.patch"
  if [[ -d "$SOONG_DIR" && -s "$SOONG_PATCH" ]]; then
    if git -C "$SOONG_DIR" apply --reverse --check "$SOONG_PATCH" 2>/dev/null; then
      echo "==> build/soong already has low-RAM patch; skipping."
    else
      echo "==> Applying 0002-soong-lowram-11gb.patch to build/soong..."
      git -C "$SOONG_DIR" apply "$SOONG_PATCH"
    fi
  fi
fi

echo "==> Done. Ready to build (e.g. . build/envsetup.sh && lunch infinity_hanoip-user && m bacon)."
