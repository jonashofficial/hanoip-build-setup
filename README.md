# hanoip-build-setup (`lunaris`)

Portable build setup for Motorola Moto G60 (`hanoip`) on **Lunaris-AOSP 16.2 (`bp4a`)**.

## 1. Prerequisites (`jonashofficial`)

- Private repository `jonashofficial/vendor_infinity-priv_keys` (`lunaris` branch, maps to `vendor/lineage-priv/keys`, also stores `rclone/rclone.conf`).
- Device/kernel/vendor/hardware trees on `lunaris` branch under `jonashofficial`.
- GitHub Fine-grained PAT with **Contents: Read-only** scoped to `vendor_infinity-priv_keys` (and `hanoip-build-setup` if private).

No custom ROM source patches are applied on this branch.

## 2. Bootstrap a fresh build machine

Everything (Git identity, `git-lfs`, `2x RAM` ZRAM with `zstd`/`lz4`, `repo` binary, `repo init -u https://github.com/Lunaris-AOSP/android -b 16.2 --git-lfs`, `local_manifests/hanoip.xml`, `repo sync`, private signing keys, `rclone`, and `~/.config/rclone/rclone.conf`) is automated:

```bash
git clone -b lunaris https://github.com/jonashofficial/hanoip-build-setup.git
GH_TOKEN="github_pat_..." ./hanoip-build-setup/setup_hanoip.sh ~/rom --sync
```

Optional flags and environment overrides:
- `--no-keys` — skip private `vendor/lineage-priv/keys` checkout (also skips `rclone.conf`)
- `--no-zram` — skip automatic `2x RAM` ZRAM setup (`ZRAM_MULT=2` by default)
- `--no-rclone` — skip installing `rclone` and copying `rclone.conf`
- `--auth` — store PAT interactively in `~/.git-credentials`
- `GIT_NAME` / `GIT_EMAIL` — override default Git identity (`JonashOfficial` / `PianoDev@seznam.cz`)
- `REPO_JOBS=4` — override parallel sync job count (defaults to `$(nproc --all)`)

## 3. Build & Upload

```bash
cd ~/rom
. b*/env*
lunch lineage_hanoip-bp4a-user
m bacon
./hanoip-build-setup/upload_rom.sh ~/rom gdrive:Lunaris --images
```
