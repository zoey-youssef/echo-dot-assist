# The first time on a real Echo

What this fork adds (the backup, the way back, the check of the model, the check of the firmware) **has run neither on
Linux nor on an Echo's TWRP**, only against the made-up Echo of its tests, on a Mac. So the first Echo goes in this
order, for the Echo 2 (`radar`), Echo Dot 3 (`donut`), Echo Dot 2 (`biscuit`) and Echo Input (`cupcake`). Until the end
of the first list this project writes nothing to it.

## Before the first backup

1. **Linux.** The whole CI run is green on the commit you use. Then, on the very PC the Echo will be plugged into:
   `make unit-setup_backup unit-setup_downloads unit-setup_space unit-fork_guard`.
2. **Each Echo's device type, from the Amazon account**, while the Echo is still registered and closed: signed in to
   Amazon in the browser, `https://alexa.amazon.com/api/devices-v2/device`, the field `deviceType` beside the Echo's
   name (not an official page, and not tried here). It has to be one of `FACTORY_CODES` in
   `devices/<codename>/device.conf`. If it is not: stop, the list here is wrong, or it is another Echo.
3. **The label and the thread**: [what to look at](DOWNLOADS.md#not-downloaded-by-the-setup).
4. **The unlock, by hand**, as the model's XDA thread says. This is the one step that nothing here protects: no backup
   exists yet, and the setup has not seen the Echo. Stop when TWRP is running.
5. **Look, without writing**, with the Echo in TWRP:

   ```sh
   adb shell cat /proc/idme/device_type_id | xxd             # the code of step 2; how it is written
   adb shell 'ls -l /dev/block/platform/*/by-name /dev/block/platform/*/*/by-name'      # userdata among them; lk, tee: where to
   adb shell cat /sys/class/block/mmcblk0/device/cid         # 32 hex digits
   adb shell df /tmp                                         # 32 MB free or more
   ```

6. **The backup, by hand** ([the command](BACKUP.md#by-hand)): it writes one file into the Echo's RAM and nothing else.
   Then **the same command again**, without restarting the Echo: it compares every partition with the copy, so it shows
   whether TWRP itself changes any.
7. **A second copy of the folder**, off this PC. Give nobody the chip's ID or an image.

Anything that stops or looks different: [report it](BACKUP.md#please-report-back), and go no further.

## Before the first flash

1. The lines that begin with `#` in the backup's `partitions.txt`: which Fire OS is on the Echo, against the one that
   would be flashed (`FIRMWARE_ID` in `device.conf`). If the Echo's is newer, read what the thread says about going back
   to an older one. Whether an older bootloader is refused, or does harm, cannot be found out without writing.
2. One Echo, and an Echo Dot 3 first if there is one: its way is the most used.
3. [Putting a partition back](BACKUP.md#putting-a-partition-back) is untried too. The way back that has been used after a
   bad flash is to flash again from TWRP.
4. Then `scripts/setup.sh <codename>`. Before its wipe it compares the backup with the Echo and the firmware file with
   its checksum, and before each install the Echo's copy of that file.

After the flash, before the Echo leaves TWRP for good: were the bootloader and the boot areas written too? Not known, and
worth reporting. This only reads; compare the two lists:

```sh
adb shell 'cd /dev/block/platform/*/by-name 2>/dev/null || cd /dev/block/platform/*/*/by-name; sha256sum lk* tee* /dev/block/mmcblk0boot0 /dev/block/mmcblk0boot1'
grep -E ' (lk|tee|mmcblk0boot)' backups/<codename>-<chip ID>-<date>/SHA256SUMS
```

A name that leads nowhere shows `e3b0c442...`, the checksum of nothing: its partition is in the backup under its
device's name ([BACKUP.md](BACKUP.md#names-that-lead-nowhere)).
