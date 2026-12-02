# Describes the `data` pool layout. 
# NOTE: this is declarative documentation of an
# already-existing pool. Never run the disko CLI against it, that would wipe the disks.
# The NixOS module only generates fileSystems entries from this, which is safe.
#
# History: originally a single 6TB WD Red (WD60EFRX). It failed in Nov 2026 and was
# replaced in place by a 2x10TB mirror via `zpool attach`.
# See docs/replacing-a-failing-drive.md
let
  # Both drives get the same layout: one GPT partition, all of it for ZFS.
  # (ZFS created these itself via `zpool attach <whole disk>`, which also adds a
  # small 8MB partition 9 that disko doesn't model. That's fine.)
  zfsDisk = id: {
    device = "/dev/disk/by-id/${id}";
    type = "disk";
    content = {
      type = "gpt";
      partitions = {
        zfs = {
          size = "100%";
          content = {
            type = "zfs";
            pool = "data";
          };
        };
      };
    };
  };
in
{
  disko.devices = {
    disk = {
      # 2x WD101EMAZ (shucked white-label HGST, CMR), mirrored
      hdd1 = zfsDisk "ata-WDC_WD101EMAZ-11G7DA0_VCG46BRN";
      hdd2 = zfsDisk "ata-WDC_WD101EMAZ-11G7DA0_VCG46KWN";
    };

    zpool = {
      data = {
        type = "zpool";
        mode = "mirror"; # RAID 1: every block on both disks
        options = {
          # 2^12 = 4096K sector alignment
          ashift = "12";
        };
        rootFsOptions = {
          compression = "lz4";
          atime = "off";
        };

        datasets = {
          # movies,tv,music
          media = {
            type = "zfs_fs";
            mountpoint = "/tank/media";
            options = {
              mountpoint = "legacy";
              recordsize = "1M"; # large sequential files
            };
            # rather than having root be the owner of the dataset, make it belong to family group
            postMountHook = ''
              chown root:family "$mountpoint"
              chmod 2775 "$mountpoint"
            '';
          };

          # file backups and such
          drive = {
            type = "zfs_fs";
            mountpoint = "/tank/drive";
            options = {
              mountpoint = "legacy";
            };
            # rather than having root be the owner of the dataset, make it belong to family group
            postMountHook = ''
              chown root:family "$mountpoint"
              chmod 2775 "$mountpoint"
            '';
          };

          # photos
          photos = {
            type = "zfs_fs";
            mountpoint = "/tank/photos";
            options = {
              mountpoint = "legacy";
              recordsize = "1M"; # large sequential files
            };
          };
        };
      };
    };
  };
}
