{
  # Disk layout for 'beryllium' via disko
  # GPT + btrfs subvolume layout. Use the ESP for bootloader files.
  disko.devices = {
    disk = {
      # Set up disk called "vdb"
      vdb = {
        device = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi0";
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              priority = 1;
              name = "ESP";
              start = "1M";
              end = "512M";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
              };
            };
            root = {
              size = "100%";
              content = {
                type = "btrfs";
                extraArgs = ["-f"]; # Override existing partition
                # BTRFS Subvolumes and where they are mounted
                subvolumes = {
                  # The rootfs, mounted at / on the disk
                  # btrfs takes compression from the first mount of the filesystem, which is /,
                  # so it must be set here for /home and /nix to get it too
                  "/rootfs" = {
                    mountOptions = ["compress=zstd" "noatime"];
                    mountpoint = "/";
                  };
                  # the home dir, mounted at /home on the disk with some nice zstd compression
                  "/home" = {
                    mountOptions = ["compress=zstd" "noatime"];
                    mountpoint = "/home";
                  };
                  # the nix dir, mounted at /nix with zstd compression
                  "/nix" = {
                    mountOptions = ["compress=zstd" "noatime"];
                    mountpoint = "/nix";
                  };
                  # Subvolume for the swapfile, mounted at /.swapvol
                  # 4GB should be good for 16GB of RAM w/o hibernation
                  "/swap" = {
                    mountpoint = "/.swapvol";
                    swap = {
                      swapfile.size = "4G";
                    };
                  };
                };
              };
            };
          };
        };
      };
    };
  };
}
