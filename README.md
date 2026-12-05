# hanoip-build-setup (`lunaris`)

Portable build setup for Motorola Moto G60 (`hanoip`) on **Lunaris-AOSP 16.2 (`bp4a`)**.

## 1. Prerequisites (`jonashofficial`)

- Private repository `jonashofficial/vendor_infinity-priv_keys` (`lunaris` branch, maps to `vendor/lineage-priv/keys`).
- Device/kernel/vendor/hardware trees on `lunaris` branch under `jonashofficial`.
- GitHub Fine-grained PAT with **Contents: Read-only** scoped to `vendor_infinity-priv_keys` (and `hanoip-build-setup` if private).

No custom ROM source patches are applied on this branch.

## 2. Bootstrap a fresh build machine

```bash
mkdir -p ~/rom && cd ~/rom
repo init -u https://github.com/Lunaris-AOSP/android -b 16.2 --git-lfs
git clone -b lunaris https://github.com/jonashofficial/hanoip-build-setup.git
GH_TOKEN="github_pat_..." ./hanoip-build-setup/setup_hanoip.sh ~/rom --sync
```

Optional flags:
- `--no-keys` — skip private `vendor/lineage-priv/keys` checkout (e.g. without PAT)
- `--auth` — store PAT interactively in `~/.git-credentials`
- `REPO_JOBS=4` — override parallel sync job count (defaults to `$(nproc --all)`)

## 3. Build

```bash
cd ~/rom
. build/envsetup.sh
lunch lineage_hanoip-bp4a-user
m bacon
```
