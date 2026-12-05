#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROM_DIR="$PWD"
DO_SYNC=0
DO_AUTH=0
NO_KEYS=0
SETUP_ZRAM=1
SETUP_RCLONE=1

GIT_NAME="${GIT_NAME:-JonashOfficial}"
GIT_EMAIL="${GIT_EMAIL:-PianoDev@seznam.cz}"
REPO_URL="${REPO_URL:-https://github.com/Lunaris-AOSP/android}"
REPO_BRANCH="${REPO_BRANCH:-16.2}"
REPO_JOBS="${REPO_JOBS:-$(nproc --all)}"
ZRAM_MULT="${ZRAM_MULT:-2}"
GH_USER="${GH_USER:-x-access-token}"

for arg in "$@"; do
  case "$arg" in
    --sync) DO_SYNC=1 ;;
    --auth) DO_AUTH=1 ;;
    --no-keys) NO_KEYS=1 ;;
    --no-zram) SETUP_ZRAM=0 ;;
    --no-rclone) SETUP_RCLONE=0 ;;
    --help|-h)
      echo "Usage: $0 [ROM_DIR] [--sync] [--auth] [--no-keys] [--no-zram] [--no-rclone]"
      echo "  ROM_DIR      Path to repo root (default: current directory)"
      echo "  --sync       Run repo sync after repo init and installing local_manifests/hanoip.xml"
      echo "  --auth       Store GitHub Fine-grained PAT in ~/.git-credentials (uses GH_TOKEN or prompts)"
      echo "  --no-keys    Install manifest without private vendor/lineage-priv/keys project"
      echo "  --no-zram    Skip automatic ZRAM (${ZRAM_MULT}x RAM) setup"
      echo "  --no-rclone  Skip installing rclone and transferring ~/.config/rclone/rclone.conf"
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

configure_git_defaults() {
  if [[ -z "$(git config --global --get user.name 2>/dev/null || true)" ]]; then
    git config --global user.name "$GIT_NAME"
    echo "==> Set git user.name=$GIT_NAME"
  fi
  if [[ -z "$(git config --global --get user.email 2>/dev/null || true)" ]]; then
    git config --global user.email "$GIT_EMAIL"
    echo "==> Set git user.email=$GIT_EMAIL"
  fi
  if [[ -z "$(git config --global --get color.ui 2>/dev/null || true)" ]]; then
    git config --global color.ui auto
  fi
  if command -v git-lfs >/dev/null 2>&1; then
    git lfs install --skip-repo >/dev/null 2>&1 || true
  fi
}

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

configure_zram() {
  local SUDO=""
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    if command -v sudo >/dev/null 2>&1; then
      SUDO="sudo"
    else
      echo "WARNING: Not running as root and sudo not found; skipping ZRAM setup." >&2
      return 0
    fi
  fi

  local mem_kib target_bytes cur_size
  mem_kib="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
  target_bytes=$((mem_kib * 1024 * ZRAM_MULT))

  $SUDO modprobe zram num_devices=1 2>/dev/null || true
  if [[ ! -e /sys/block/zram0 ]] && command -v apt-get >/dev/null 2>&1; then
    echo "==> Installing linux-modules-extra-$(uname -r) for zram..."
    $SUDO apt-get update -qq && $SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "linux-modules-extra-$(uname -r)" && $SUDO modprobe zram num_devices=1 || true
  fi

  if [[ ! -e /sys/block/zram0 ]]; then
    echo "WARNING: /sys/block/zram0 unavailable; skipping ZRAM setup." >&2
    return 0
  fi

  cur_size="$(cat /sys/block/zram0/disksize 2>/dev/null || echo 0)"
  if grep -q '^/dev/zram0[[:space:]]' /proc/swaps 2>/dev/null && [[ "$cur_size" -ge $((target_bytes - 67108864)) ]]; then
    echo "==> ZRAM already active ($((cur_size / 1024 / 1024)) MiB)."
    return 0
  fi

  echo "==> Configuring ZRAM to ${ZRAM_MULT}x RAM ($((target_bytes / 1024 / 1024)) MiB)..."
  if grep -q '^/dev/zram0[[:space:]]' /proc/swaps 2>/dev/null; then
    $SUDO swapoff /dev/zram0
  fi
  echo 1 | $SUDO tee /sys/block/zram0/reset >/dev/null

  if grep -qw zstd /sys/block/zram0/comp_algorithm 2>/dev/null; then
    echo zstd | $SUDO tee /sys/block/zram0/comp_algorithm >/dev/null || true
  elif grep -qw lz4 /sys/block/zram0/comp_algorithm 2>/dev/null; then
    echo lz4 | $SUDO tee /sys/block/zram0/comp_algorithm >/dev/null || true
  fi

  echo "$target_bytes" | $SUDO tee /sys/block/zram0/disksize >/dev/null
  $SUDO mkswap /dev/zram0 >/dev/null
  $SUDO swapon -p 100 /dev/zram0
  $SUDO sysctl -w vm.swappiness=100 vm.page-cluster=0 >/dev/null 2>&1 || true
  swapon --show=NAME,SIZE,USED,PRIO /dev/zram0 2>/dev/null || true
}

configure_rclone() {
  if [[ "$SETUP_RCLONE" -eq 0 || "$NO_KEYS" -eq 1 ]]; then
    return 0
  fi

  local SUDO=""
  if [[ "${EUID:-$(id -u)}" -ne 0 ]] && command -v sudo >/dev/null 2>&1; then
    SUDO="sudo"
  fi

  if ! command -v rclone >/dev/null 2>&1; then
    if [[ "${EUID:-$(id -u)}" -eq 0 || -n "$SUDO" ]] && command -v apt-get >/dev/null 2>&1; then
      echo "==> Installing rclone..."
      $SUDO apt-get update -qq && $SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y -qq rclone || true
    fi
  fi

  local src="$ROM_DIR/vendor/lineage-priv/keys/rclone/rclone.conf"
  local dst_dir="${HOME}/.config/rclone"
  local dst="$dst_dir/rclone.conf"
  if [[ -f "$src" ]]; then
    (
      umask 077
      mkdir -p "$dst_dir"
      chmod 700 "$dst_dir"
      if [[ ! -f "$dst" ]] || ! cmp -s "$src" "$dst"; then
        cp "$src" "$dst"
        chmod 600 "$dst"
        echo "==> Installed rclone configuration into $dst (chmod 600)."
      else
        chmod 600 "$dst"
        echo "==> rclone configuration in $dst already up to date."
      fi
    )
  fi
}

ensure_repo_bin() {
  if command -v repo >/dev/null 2>&1; then
    return 0
  fi
  echo "==> Installing git-repo tool..."
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o /usr/local/bin/repo
    chmod +x /usr/local/bin/repo
    export PATH="/usr/local/bin:$PATH"
  elif command -v sudo >/dev/null 2>&1; then
    local tmp_repo
    tmp_repo="$(mktemp)"
    curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o "$tmp_repo"
    sudo install -m 0755 "$tmp_repo" /usr/local/bin/repo
    rm -f "$tmp_repo"
    export PATH="/usr/local/bin:$PATH"
  else
    mkdir -p "${HOME}/.local/bin"
    curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o "${HOME}/.local/bin/repo"
    chmod +x "${HOME}/.local/bin/repo"
    export PATH="${HOME}/.local/bin:$PATH"
  fi
}

configure_git_defaults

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

if [[ "$DO_AUTH" -eq 1 && "$DO_SYNC" -eq 0 && ! -d "$ROM_DIR/.repo" ]]; then
  exit 0
fi

if [[ "$SETUP_ZRAM" -eq 1 ]]; then
  configure_zram
fi

mkdir -p "$ROM_DIR"
if [[ ! -d "$ROM_DIR/.repo" ]]; then
  ensure_repo_bin
  echo "==> Running repo init ($REPO_URL -b $REPO_BRANCH --git-lfs)..."
  (cd "$ROM_DIR" && repo init -u "$REPO_URL" -b "$REPO_BRANCH" --git-lfs)
fi

echo "==> Installing local_manifests/hanoip.xml into $ROM_DIR/.repo/local_manifests/"
mkdir -p "$ROM_DIR/.repo/local_manifests"
if [[ "$NO_KEYS" -eq 1 ]]; then
  grep -v "vendor_infinity-priv_keys" "$SCRIPT_DIR/local_manifests/hanoip.xml" > "$ROM_DIR/.repo/local_manifests/hanoip.xml"
else
  cp "$SCRIPT_DIR/local_manifests/hanoip.xml" "$ROM_DIR/.repo/local_manifests/hanoip.xml"
fi

if [[ -d "$ROM_DIR/.repo/manifests" ]] && [[ -n "$(git -C "$ROM_DIR/.repo/manifests" status -s)" ]]; then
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
  ensure_repo_bin
  echo "==> Syncing repositories..."
  (cd "$ROM_DIR" && repo sync -c -j"$REPO_JOBS" --force-sync --no-clone-bundle --no-tags)
fi

if [[ -d "$ROM_DIR/vendor/lineage-priv/keys" ]]; then
  chmod 600 "$ROM_DIR/vendor/lineage-priv/keys/"*.pk8 2>/dev/null || true
fi

configure_rclone

echo "==> Done. Build with: . build/envsetup.sh && lunch lineage_hanoip-bp4a-user && m bacon"
echo "==> After build, upload to Google Drive with: $SCRIPT_DIR/upload_rom.sh $ROM_DIR"
