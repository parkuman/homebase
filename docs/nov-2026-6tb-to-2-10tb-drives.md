# Replacing a failing drive

One of my drives (the 6TB WD Red drive) that was given to me started to fail.

I noticed this because the Healthcheck for backing up to dad's nas was failing.

```bash
zpool status data
```

Showed some files were corrupted. I bought two 10TB drives to replace.

The pool was a single disk (no redundancy), so ZFS could _detect_ the corruption
via checksums but couldn't _repair_ it. The plan: turn the pool into a 2x10TB
mirror (ZFS's RAID 1) in place, without recreating it. Pool name, datasets,
mountpoints, snapshots, and Immich paths all stay the same.

# Diagnosing a failing drive

```bash
sudo zpool status -xv           # pool health + list of corrupted files
sudo smartctl -a /dev/disk/by-id/<drive>
```

In `zpool status`, the `READ / WRITE / CKSUM` columns are error counts per device.
`DEGRADED ... too many errors` means ZFS has given up trusting it.

In SMART, ignore `overall-health: PASSED` (it passes until the drive is basically
dead). The raw values that matter:

| Attribute                    | Healthy | My dying 6TB                |
| ---------------------------- | ------- | --------------------------- |
| 5 `Reallocated_Sector_Ct`    | 0       | 227                         |
| 197 `Current_Pending_Sector` | 0       | 13                          |
| 198 `Offline_Uncorrectable`  | 0       | 0                           |
| 199 `UDMA_CRC_Error_Count`   | 0       | 2 (that's cables, not disk) |

Any nonzero reallocated/pending that is _growing_ = replace the drive.

# Vetting a used replacement drive

Both 10TB drives were second hand, so test before trusting:

```bash
nix-shell -p smartmontools   # or have services.smartd enabled
D=/dev/disk/by-id/ata-XXXX
sudo smartctl -x $D | less
```

Look for:

- Reallocated / Pending / Uncorrectable / CRC = 0
- No entries in the error log
- `Power_On_Hours` (age)
- Temperature stats (`Highest Temperature`, `Time in Over-Temperature`)
- CMR not SMR (SMR drives are bad for ZFS resilvers)

Then run the long test:

```bash
sudo smartctl -t long $D                               # runs in drive firmware
sudo smartctl -c $D | grep -A1 "Self-test execution"   # progress
sudo smartctl -l selftest $D                           # result
```

- The test runs inside the drive. SSH disconnecting / exiting the nix-shell is fine.
- A reboot/power off/spindown aborts it. Log will say "Aborted"/"Interrupted", just rerun.
- Afterwards, re-check that reallocated/pending is still 0.

## My drives

**10TB #1** `ata-WDC_WD101EMAZ-11G7DA0_VCG46BRN`

- WD101EMAZ = white-label HGST helium drive shucked from a WD Elements/Easystore. CMR.
- 6,719 hours, 0 reallocated/pending/CRC, no errors. Long test passed (~17h).
- Concern: lived hot. Max 72°C (spec 65°C), ~89 days total over temp limit. Probably
  a USB enclosure with no airflow. Sits at ~38°C in the NAS. Mirror covers it.

**10TB #2** `ata-WDC_WD101EMAZ-11G7DA0_VCG46KWN`

- Same model, 6,801 hours, 0 reallocated/pending/CRC, no errors.
- Much less heat abuse than #1: max 66°C, only ~18h total over temp limit.
- Came with a leftover partition from the previous owner (`-part1`), so needed
  `labelclear`/`wipefs` on the partition _and_ the whole disk.
- Long test: TODO

# Swapping drives with only 2 drive slots

I only have cable space for 2 drives, so the old drive and both new ones can't
all be connected at once. Do it as a relay: old -> new1, then new1 -> new2.

There are two windows with no redundancy (while new1 copies from the dying drive,
and while new2 copies from new1). Unavoidable with 2 slots.

## Phase 0: Prep

```bash
sudo systemctl stop immich-server immich-machine-learning   # stop writes to the pool
sudo systemctl stop restic-backups-dad.timer                # see below
zfs list -o name,used data                                  # how much data will be copied
```

Why pause restic: new backups can't read the corrupted files, so they'll be missing
from new snapshots. Pruning (`--keep-daily 7 / weekly 4 / monthly 12`) will eventually
age out the old snapshots that still have good copies. Don't resume until the bad
files are restored.

## Phase 1: Old drive + new #1

Power off, connect new #1 alongside the old drive, boot.

```bash
ls -l /dev/disk/by-id/ | grep ata- | grep -v part    # find the new drive
NEW1=/dev/disk/by-id/ata-XXXX
OLD=ata-WDC_WD60EFRX-68MYMN1_WD-WX21D84R1S8Y-part1    # name as shown in zpool status
```

Vet it (see above), then wipe whatever the previous owner left on it.
**Triple check it's the right device.**

```bash
sudo wipefs -n $NEW1             # dry run, shows what's on it
sudo zpool labelclear -f $NEW1   # clears old ZFS labels; error is fine if none
sudo wipefs -a $NEW1
```

Attach as a mirror of the old drive:

```bash
sudo zpool attach data $OLD $NEW1
watch -n 30 zpool status -v data
```

- Giving ZFS the whole disk is fine; it makes its own GPT partition.
- Resilver runs in the kernel. SSH dropping doesn't stop it, only `watch` dies.
- It can only copy from the dying drive, so already-corrupted files stay corrupted
  and more may appear in the error list. Good files copy over intact.

What happened for me: resilver finished, then ZFS **FAULTED** the old drive
(`too many errors`), leaving the pool running on the 10TB alone. That's fine,
it's exactly why we mirror first. I then ran a scrub to verify every block on
the new drive against its checksum:

```bash
sudo zpool scrub data
zpool status -v data    # want: 0 errors on the new drive
```

Save the list of corrupted files somewhere _not_ on the pool (needed for Phase 3):

```bash
zpool status -v data > ~/zfs-errors.txt
```

Drop the old drive from the pool:

```bash
sudo zpool detach data $OLD
zpool status data    # ONLINE, just the 10TB, no mirror-0
```

## Phase 2: New #1 + new #2

Power off, remove the old 6TB, connect new #2, boot.

```bash
zpool status data               # should be ONLINE on new #1
sudo zpool import data          # only if the pool is missing
```

Vet + wipe new #2 the same as Phase 1. Then attach it to new #1, using the
device name exactly as `zpool status` shows it:

```bash
NEW2=/dev/disk/by-id/ata-XXXX
sudo zpool attach data ata-WDC_WD101EMAZ-11G7DA0_VCG46BRN $NEW2
watch -n 30 zpool status data
```

This one copies from a healthy drive, so it's fast and should be clean.

Grow the pool from 6TB to 10TB (the mirror is limited to the smallest member,
which was the 6TB until it was detached):

```bash
sudo zpool set autoexpand=on data
sudo zpool online -e data <NEW1-name> <NEW2-name>
zpool list data    # SIZE ~9.1T
```

## Phase 3: Restore corrupted files + finish

Restore each file from `~/zfs-errors.txt` out of a restic snapshot from before
the corruption:

```bash
restic snapshots    # pick one from before the drive started failing
restic restore <snap> --target /tmp/r \
  --include /tank/photos/library/admin/2018/05/11/IMG_0049.jpg   # repeat --include per file
```

Copy back over the bad files and `chown immich:immich`. If restic doesn't have
a good copy, delete and re-import from the original source.

Immich thumbnails (`/tank/photos/thumbs`) and `encoded-video` aren't backed up,
just delete them and regenerate in Immich: Admin -> Jobs -> Generate Thumbnails.

ZFS auto-snapshots don't help here, they share the same bad blocks.

Clear errors and verify:

```bash
sudo zpool clear data
sudo zpool scrub data
zpool status -v data    # 0 errors, empty error list
```

Restart services:

```bash
sudo systemctl start immich-server immich-machine-learning restic-backups-dad.timer
```

Wipe the old drive (`wipefs -a`) and get rid of it. Don't reuse it as a backup.

## Update disko.nix

Make `nix/hosts/nixos/nas/disko.nix` match reality: add `hdd2`, update device
ids, and set `mode = "mirror";` on `zpool.data`.

**Never run the disko CLI against a live pool, it will wipe the disks.** The disko
NixOS module only generates `fileSystems` entries, and datasets mount by name
(`data/photos` etc.), so `nixos-rebuild switch` is safe.

# Lessons / prevention

- A single-disk pool detects corruption but can't fix it. Mirror from the start.
- `services.zfs.autoScrub` only reports; it caught this, but only because restic
  then failed and the healthcheck pinged me.
- Enable `services.smartd.enable = true;` to get warned about growing
  reallocated/pending sectors and temperature _before_ files get corrupted.
- Consider `services.zfs.zed` email alerts so pool state changes notify directly.
- Used drives: check temperature history and hours, not just the PASSED line.
- Ideally buy mirror drives from different batches/sources so they don't fail
  together. Mine came from the same server, so watch both.
