# hanoip-build-setup

Portable build setup for Motorola Moto G60 (`hanoip`) on Project Infinity-X (Android 17).

## 1. One-time GitHub setup (`jonashofficial`)

1. Create a **PRIVATE** repository `jonashofficial/vendor_infinity-priv_keys` and push `/root/rom/vendor/infinity-priv/keys`.
2. Create a repository `jonashofficial/hanoip-build-setup` (public or private) and push this directory.
3. On GitHub (**Settings -> Developer settings -> Fine-grained tokens**), generate a read-only token scoped to `vendor_infinity-priv_keys` (and `hanoip-build-setup` if private) with **Contents: Read-only**.

## 2. Bootstrap a fresh build machine

```bash
mkdir -p ~/rom && cd ~/rom
repo init -u https://github.com/ProjectInfinity-X/manifest -b 17.0 --git-lfs
git clone https://github.com/jonashofficial/hanoip-build-setup.git
GH_TOKEN="github_pat_..." ./hanoip-build-setup/setup_hanoip.sh ~/rom --sync
# For ~11 GB RAM machines, also pass --lowram
```

Then build:

```bash
cd ~/rom
. build/envsetup.sh
lunch infinity_hanoip-user
m bacon
```
