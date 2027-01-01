# What the guided setup downloads, and where each file is checked

Everything the setup (`scripts/setup.sh`) fetches and then runs, builds with, or writes to an Echo. A file that is not
the pinned one is not used, and is deleted (one you downloaded yourself is moved aside or left where it is). Tests:
`make unit-setup_downloads`, `make unit-setup_firebreak`; the firmware at the flash: `make unit-setup_backup`.

| What | For | From | Held to | Checked in |
|---|---|---|---|---|
| Amazon's firmware (`.bin`) | flashed onto the Echo | **you**, in the browser (FTVDB) | SHA-256, `FIRMWARE_SHA256` in the model's `device.conf`; on the Echo 2, Echo Dot 2 and 3 and Echo Input again right before the wipe, and the Echo's copy before each install | `need_files`, `firmware_checked`, `firmware_arrived`, `scripts/lib/setup.sh` |
| `boot.img`, system image out of it (Echo Shows) | flashed onto the Echo | the firmware above | SHA-256, `BOOT_SHA256`, `SYSTEM_IMG_SHA256` in `device.conf` | the model's `setup.sh`, `scripts/install-boot.sh` |
| Android NDK r21e | builds the Echo's programs | dl.google.com, 1190670072 bytes | SHA-256, `NDK_SHA256` (Google's SHA-1: `c3ebc83c96a4d7f539bd72c241b2be9dcd29bda9`) | `ndk_get`, `scripts/lib/setup.sh`; CI: `build.yml` |
| Kernel sources | build the Wi-Fi motion module | cdn.kernel.org | SHA-256, `KSRC_SHA256` | `scripts/kernel-tools.sh`; pins in `device.mk`, `Makefile` |
| Kernel compiler | same | android.googlesource.com | a SHA-256 over every file in it, `KCC_DIGEST` | same |
| Magisk v30.7, `magiskpolicy` out of it | patches the Echo's SELinux policy; runs on the Dots | github.com/topjohnwu | SHA-256 of both | `magiskpolicy_get`, `scripts/lib/setup.sh` |
| `adbd` (Echo Shows) | goes into the boot image | dl.google.com, Android 7.1.1 emulator image | SHA-256, `ADBD_SHA256` in `device.conf` | `adbd_get`, `scripts/lib/setup.sh` |
| `qemu-arm` (Echo Shows, where the PC has none) | runs `magiskpolicy` on the PC | github.com/multiarch | SHA-256, `QEMU_SHA256` there | `qemu_arm`, `scripts/lib/setup.sh` |
| OpenThread's sources (Echo 4) | build the radio's programs | github.com | SHA-256 | `scripts/otbr-build.sh`, `scripts/gprcp-build.sh` |
| Simple Keyboard (Echo Shows, if wanted) | app on the Echo | github.com/rkkr | SHA-256, `KEYBOARD_SHA` | `keyboard_get`, `scripts/lib/kiosk.sh` |
| Kiosk Satellite (Echo Shows, if wanted) | app on the Echo | github.com/jxlarrea, newest release | who signed it, `KIOSK_CERT` (not one version: the app updates itself) | `kiosk_get`, `scripts/lib/apkcert.py` |
| gamer-firebreak (Echo Dot 4 and 5, Echo 4) | roots the Echo and writes its image | github.com/Gamer92000 | one commit, `FIREBREAK_COMMIT`; no changed file | `firebreak_pin`, `scripts/lib/firebreak.sh` |
| `uv`'s installer (same models, where the PC has none) | installs `uv`, which runs gamer-firebreak | astral.sh, 0.14.0 | SHA-256, `UV_SHA256`; it checks the `uv` it fetches | `uv_install`, `scripts/lib/firebreak.sh` |
| This project's own builds and layers | installed on the Echo | this fork's releases | a signature with this fork's key, or GitHub's SHA-256 for a layer. There are none yet: nothing is fetched | `scripts/lib/build.sh`, `scripts/lib/firebreak.sh` |

## Not downloaded by the setup

**The unlock (amonet, kamakiri), TWRP and boot-root.** They come from the model's XDA thread, by hand, as their author
asks. The setup neither fetches nor reads them, so it cannot check them either, and its own check of the model
([BACKUP.md](BACKUP.md#is-it-the-model-you-chose)) comes only after the unlock. Before you open the Echo:

- The **model number on its label** is the one the thread is for: XC56PY (Echo 2), D9N29T (Echo Dot 3), C1125P (Echo
  Input), RS03QR (Echo Dot 2). Another Dot 3, C78MP8 or 36EBT3, is another Echo.
- The files are from the **thread's first post** or its author's own release page, in the version the thread names now.
  Compare the checksum where the thread gives one. Keep the files, and write down their SHA-256 (`sha256sum <file>`).
- You have read which **Fire OS versions and board revisions** the thread is for, and its part on **bringing an Echo
  back** (unbrick), before the first command.
- You run it on **Linux on the PC itself**, not in a virtual machine.

## Not pinned here

- What the PC's package manager installs (`adb`, `fastboot`, `python3`, a compiler ...): it checks its own signatures. Nor `zig`, which
  an Echo 4's build asks you to install yourself.
- What gamer-firebreak fetches when it runs. Its Python packages are pinned by version, not by checksum (it has no lock
  file in git), and what it downloads for an Echo is its own to check.
- An NDK, kernel tools or `uv` that are already there: only what the setup downloads itself is checked. The NDK gets its
  name only once it is unpacked whole. If an older checkout's setup broke off while unpacking it, delete
  `toolchain/android-ndk-r21e` yourself.
- The NDK pin: Google publishes a SHA-1 and the size
  ([repository2-3.xml](https://dl.google.com/android/repository/repository2-3.xml)), no SHA-256. The file that has both
  was fetched on 2026-12-31, and the pin is its SHA-256.
