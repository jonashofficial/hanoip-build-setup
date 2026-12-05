#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROM_DIR="$PWD"
DO_SYNC=0
DO_AUTH=0
NO_KEYS=0
GH_USER="${GH_USER:-x-access-token}"
REPO_JOBS="${REPO_JOBS:-$(nproc --all)}"

for arg in "$@"; do
  case "$arg" in
    --sync) DO_SYNC=1 ;;
    --auth) DO_AUTH=1 ;;
    --no-keys) NO_KEYS=1 ;;
    --help|-h)
      echo "Usage: $0 [ROM_DIR] [--sync] [--auth] [--no-keys]"
      echo "  ROM_DIR     Path to repo root (default: current directory)"
      echo "  --sync      Run repo sync after installing local_manifests/hanoip.xml"
      echo "  --auth      Store GitHub Fine-grained PAT in ~/.git-credentials (uses GH_TOKEN or prompts)"
      echo "  --no-keys   Install manifest without private vendor/lineage-priv/keys project"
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
  (cd "$ROM_DIR" && repo sync -c -j"$REPO_JOBS" --force-sync --no-clone-bundle --no-tags)
fi

if [[ -d "$ROM_DIR/vendor/lineage-priv/keys" ]]; then
  chmod 600 "$ROM_DIR/vendor/lineage-priv/keys/"*.pk8 2>/dev/null || true
fi

echo "==> Done. Ready to build (e.g. . build/envsetup.sh && lunch lineage_hanoip-bp4a-user && m bacon)."
