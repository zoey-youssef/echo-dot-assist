# The backup before anything is written

On the Echo 2 (`radar`), Echo Dot 2 (`biscuit`), Echo Dot 3 (`donut`) and Echo Input (`cupcake`), the guided setup
copies the Echo's partitions from TWRP to this PC before it wipes or writes any of them
([`scripts/lib/backup.sh`](../scripts/lib/backup.sh)). Anything that does not match, a connection that breaks off, a
full disk: it stops, and nothing has been written.

**Not tried on an Echo yet**, neither the copying nor the way back: [the first time, in which order](FIRST-FLASH.md).
The tests run against a made-up Echo. What is assumed of the real one's TWRP, and looked at by the setup before the
first copy, so that a wrong guess stops it:

- partitions by name under `/dev/block/platform/.../by-name`, `userdata` among them, and both boot areas
  (`mmcblk0boot0`, `mmcblk0boot1`);
- `/sys/class/block/mmcblk0/device/cid`, the storage chip's own ID;
- `dd` (or `toybox dd`), `sha256sum`, `readlink`, and 32 MB of room in `/tmp`;
- `adb pull`. Putting a partition back also needs `toybox dd`, `umount`, `adb push`, a readable `/proc/mounts` and
  `/sys/class/block/<partition>/holders`.

## Is it the model you chose?

The setup asks for the model in a menu. Another model's firmware can leave an Echo that no longer starts, so before the
wipe, and before the root, network and install steps, the Echo's own word is asked:

1. **The factory's code** (`/proc/idme/device_type_id`), before anything is copied. Another model's code, or one not
   known for the chosen model: it stops. Another model's code counts wherever it stands in the answer, in small letters
   too. If TWRP shows no code, or something else, that is said, and the second word decides. The answer as it came is in
   `setup.log` and in the backup's `partitions.txt` (`# factory raw:`).
2. **The Fire OS on the Echo**: the model named in each system partition (`ro.product.device`), read in the backup's
   copy on this PC. Every name found has to be the chosen model's. Another one, or none at all: it stops. The factory's
   code alone is never enough.

If the Echo runs Fire OS at that moment, `getprop ro.product.device` is asked instead of the factory's code. What TWRP
calls itself does not count: that is up to whoever built it. Neither does the size of the partitions, which is not known
for each model here. There is no switch to go on without.

Both words are kept in the backup's `partitions.txt`. A later run compares the model and the code with it, and goes by
the Fire OS in the backup, since the one on the Echo may be half written by then.

**What is assumed.** The Dot 2's code was read off an Echo (`re-davs-login.md`). The others were not. They are from
the public lists of [alexa_media_player](https://github.com/alandtse/alexa_media_player/blob/HEAD/custom_components/alexa_media/const.py)
and [ioBroker.alexa2](https://github.com/Apollon77/ioBroker.alexa2/blob/HEAD/src/lib/constants.ts), looked at on
2026-12-31. For the Echo Dot 3 they name three, and one may be the 2019 refresh, a different Echo (`crumpet`): there the
Fire OS tells them apart. That TWRP shows the code at all is not known either. A wrong guess here stops the setup; it
does not let a wrong model through. The name in the Fire OS is the one this project found in each model's firmware.

## Names that lead nowhere

Not known until an Echo is on USB: what the names `lk` and `tee` (the bootloader) lead to on an Echo 2 or Echo Dot 3.
The TWRP of the Echo Shows points them at `/dev/null`, so that nothing can write there. The setup takes that: it says
which names lead nowhere, and copies what is there under its device's name (`mmcblk0p1.img`). A bootloader partition
that cannot be read at all is named and left out. For `system`, `boot`, `vendor` or any other it stops, since there would
be nothing to go back to.

## Please report back

After the first try on an Echo, whatever came of it, in this fork's issues (GitHub leaves them off on a new
fork: whoever makes it switches them on, Settings > General > Features):

- the model, and the unlock's version;
- what the setup said about the model, and the lines of `partitions.txt` that begin with `model`, `factory` (the
  model's code, the same on every Echo of it) and `#`;
- what the setup said about names that lead nowhere, or partitions it cannot read;
- if it stopped: the message, and the line after "why:";
- from the backup's `partitions.txt`: the lines that begin with `nowhere`, `unread` or `skip`, and the first two words
  of the others.

**Leave out** the line that begins with `cid` (your Echo's own ID), the folder's name, which has it too, and every
`.img` file.

## Which steps wait for it

- The flash step, before its wipe; the root, network and install steps too, however you came to them: a step skipped,
  "Keep it as it is" on a rooted Echo, `--from`. An Echo without a backup is restarted into TWRP for it.
- Not the unlock: it is done by hand before TWRP is there, and writes its own parts. If the unlock goes wrong, this
  backup does not exist yet. **The model check comes after the unlock too**: that the Echo is the one the thread is for,
  only you can check, on its label, before you open it ([what to look at](DOWNLOADS.md#not-downloaded-by-the-setup)).
- Not what you run by hand (`scripts/install-system.sh`, the steps in a model's README), nor updates later on.

A backup counts for one Echo only, by its storage chip's ID, never by its serial number. Before the setup's first write
it reads every partition once more, and all of them have to be as in the backup.

From that first write on (the file `WRITTEN`), a later run compares the chip's ID and the list of partitions, and says
that it compares no more: the system and boot partitions are the setup's own by then. The boot areas (preloader, IDs)
are not compared either. Amazon's firmware file has a preloader in it, and nothing here proves that the Echo's TWRP
does not write it. **Keep that first backup**: it is the only one from before the flash.

## What it is

The Echo **as it was when the backup was made**: after the unlock, so not as Amazon sold it. If it was flashed before
without a backup, that firmware is what is in it. `partitions.txt` names the build found in each system image, and the
folder's name has the date. For a copy from before the unlock, see the model's XDA thread.

`backups/<codename>-<chip ID>-<date>/` holds:

- `<name>.img`, one per partition, by TWRP's names, or by the device's where a partition has none;
- `mmcblk0boot0.img`, `mmcblk0boot1.img`: the storage's boot areas (the preloader; the Echo's IDs);
- `mmcblk0-head.img`, `mmcblk0-tail.img`: the partition table, and the spare one at the storage's end;
- `partitions.txt`: the chip's ID, each partition and its size, what was not copied (`skip`), the model, the builds;
- `SHA256SUMS`: the checksums, as the Echo computed them;
- `VERIFIED`: written last. A folder without it is not a finished backup.
- `WRITTEN`: when the setup first wrote to this Echo. Not there after a backup made by hand.

Not copied: `userdata` and `cache`, which the flash wipes, and `mmcblk0rpmb`, which cannot be read.

It has this Echo's serial number, addresses and keys in it. Keep a second copy; give it to nobody.

## When the setup refuses

It says what is wrong on the screen, with the rest at the end of `build/<codename>/setup.log`.

- **"was never finished"**: an earlier try stopped half way. Move the folder out of `backups/`, then try again.
- **"no longer what was copied"**: a file in the folder changed since. If the setup has not written to the Echo yet, move
  the folder away and try again. If it has, a new backup would only have the half-made install: put the damaged file
  back from your second copy.
- **"not the model you chose"**, **"says it is"**: see above. Look at the model number on the Echo's label, and choose
  that one. If a copy was begun, delete its folder first.
- **"Cannot tell which model"**, **"is not one known"**: nothing here can say that it is safe. Please report it.
- **"not what its backup has"**: the Echo changed since the backup, and the setup has not written to it yet. To back it
  up as it is now, move the old folder away and keep it: it is the older state.
- **"cannot read"**, **"points at /dev/null"**: see above, and please report it.
- **"list of partitions is not as expected"**, **"lacks dd or sha256sum"**, **"Trying out how copies are made"**: this
  TWRP is not what this was written for. There is no switch to go on without.

## By hand

With the Echo in TWRP on adb, from the repository's folder (`donut`: your model's codename):

```sh
DEVICE=donut LOG=/tmp/backup.log bash -c '. scripts/lib/setup.sh; backup_partitions'
```

It writes nothing to the Echo but one file in `/tmp`, which is its RAM: a safe first test. It does not count as the
start of writing: run the setup later, and it compares every partition with this backup first. Check a backup later:

```sh
cd backups/<codename>-<chip ID>-<date> && sha256sum -c SHA256SUMS
```

## Putting a partition back

With the Echo in TWRP, on USB:

```sh
scripts/restore-partition.sh backups/<codename>-<chip ID>-<date> system_a boot_a
```

It puts back `system`, `boot` and `vendor` of either slot (`_a`, `_b`), what an install writes, and refuses every other
name: a wrong byte in `lk`, `tee`, `preloader`, `recovery` or the boot areas, and the Echo may not start again. For
those, and for an Echo whose TWRP does not start, the XDA thread is the place.

It checks the images, that this is the Echo they came from, and that the partition is the same one of the same size. It
unmounts it, asks you to type its name, writes it in pieces, and reads each piece and then the whole back. If it stops
half way, or you stop it with Ctrl-C, leave the Echo in TWRP and run it again: it goes on where it stopped. Put back
`system` and `boot` of one slot together, since they belong together.

**Which slot starts is not put back.** That is kept in `misc`, and each install moved it. With one slot put back, the
Echo may still start the other one. So put back both slots, or ask which one starts and put back that one:

```sh
adb shell bcbtool get_active     # a or b
scripts/restore-partition.sh backups/<codename>-<chip ID>-<date> system_a boot_a system_b boot_b
```

**The images are from before the flash, the bootloader may not be.** Amazon's firmware file has an `lk`, a `tee` and a
preloader in it, and nothing here proves that the Echo's TWRP does not write them. Whether the old system starts with
newer ones is not known: nobody has tried this on an Echo. The way back that has been used is to flash the firmware
again from TWRP.
