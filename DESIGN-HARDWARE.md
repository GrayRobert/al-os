# AL-OS hardware support plan (design only, nothing here is built)

Status: plan written after v0.8.1. Facts in section 1 were read from the published v0.8.1 image and the Alpine linux-lts 7.3.7-1 kernel package config. Nothing was tested on any machine except Rob's ASUS Chromebox (Intel 7265), and v0.8.1 itself has not booted there yet (v0.7.3 is the last image that did).

## 1. What v0.8.1 supports today (verified by reading the image)

The init loads a fixed list of 37 modules and nothing else. Checked: the list in `src/init`, the files in the published initramfs, and `CONFIG_*` in the kernel package.

| Area | In the image | Not in the image |
| --- | --- | --- |
| Boot | BIOS (syslinux) and UEFI (systemd-boot), 64-bit x86 only | 32-bit x86, ARM, Apple Silicon |
| USB | xhci, ehci (usb-common, usbcore, xhci-hcd, xhci-pci, ehci-hcd, ehci-pci), usb-storage, uas | uhci/ohci (old USB 1 controllers) |
| Storage | SATA/AHCI (libata, libahci, ahci), NVMe (nvme-core, nvme), SCSI disk, USB mass storage | SD/eMMC (mmc, sdhci: many Chromebooks and small PCs boot from these), IDE (ata_piix), virtio-blk, RAID |
| Filesystems | vfat with nls_cp437/ascii/iso8859-1/utf8 (boot stick and ALOSDATA are FAT) | ext4, exfat, ntfs |
| Display | Built into the kernel: EFI framebuffer, simple-framebuffer, simpledrm, framebuffer console. Text console at the firmware's resolution. | Native GPU drivers (i915, amdgpu, nouveau). Not needed for a text console. A machine whose firmware gives no framebuffer will have a blank screen. |
| Keyboard | AT keyboard (i8042) built in; USB keyboards via hid, hid-generic, usbhid | I2C keyboards and touchpads (i2c-hid), Bluetooth |
| Ethernet | none | every ethernet driver (e1000e, igb, r8169, USB ethernet such as r8152, ax88179, cdc_ncm/rndis) |
| WiFi | cfg80211, mac80211, rfkill, libarc4, ccm/ctr/gcm/cmac, iwlwifi, iwlmvm, af_packet. Firmware: iwlwifi-7265-17 and iwlwifi-7265D-29 only. Userland: wpa_supplicant 2.12.1, openssl 3.5.10, udhcpc, ntpd. | all other WiFi chips and firmware; newer Intel chips (they need iwlmld or other iwlmvm firmware); WPA3/enterprise is untested and not offered |
| Machine type | Rob's Chromebox boots v0.7.3 (storage, USB keyboard, console) | anything else: untested |

Image sizes now (measured): kernel 15.3 MB, initramfs 7.8 MB (xz; 32 MB unpacked; the 37 modules are 16 MB unpacked), the two 7265 firmware files 282 KB and 292 KB (compressed, stored twice in two paths = 1.16 MB unpacked), the whole release 63.5 MB (embed model 37 MB, llama binaries 13 MB each, almem, lua, alvault 0.76 MB).

So on another PC today: it will probably boot if the disk is SATA, NVMe or USB and the firmware gives a framebuffer. It will have no network unless the WiFi chip is a 7265. It will not see SD/eMMC storage. Those are inferences from the config, not tests.

## 2. Design

### 2.1 Detect, then load (replaces the fixed list)
- At boot, walk `/sys/bus/{pci,usb}/devices/*/modalias` and `/sys/bus/*/devices/*/uevent` and match them against the kernel's own `modules.alias`, shipped in the initramfs (kernel package file, about 1 MB, compresses small). This is what `modprobe` does; Alpine's busybox `modprobe -a` can do it. Replace the hand-written `for m in ...` list with: base set (storage, FAT, USB, HID) loaded always, plus whatever the aliases say is present.
- Dependency order comes from `modules.dep` (already checked at build time: "modules: 37 loaded in a valid dependency order"). The build check stays and extends to every pack.
- The init prints one line per loaded driver and per device that had no driver ("no driver for 10ec:8168"), so a photo of the screen tells us what is missing. Debug entry shows full detail as now.
- Firmware: the kernel asks for firmware by file name; the init looks in the initramfs pack, then in the data drawer (2.3).

### 2.2 Driver and firmware packs
Packs are plain directories of `.ko` plus the firmware they need, built in CI from pinned Alpine packages (same SHA-256 pinning as v0.8). Two kinds: always in the initramfs (small), and optional files on the boot partition loaded at boot (large).

Size budget. Module sizes are from the kernel package (gzip, as shipped); unpacked they are about 3-4x larger (iwlwifi: 256 KB gz, 1.04 MB unpacked). Firmware sizes are the Alpine package sizes; where a package is a whole vendor family the pack must select only the files the modules ask for (found from `modinfo -F firmware`), so real packs are much smaller than the package.

| Pack | Contents | Modules (gz) | Firmware source package | Package size | Planned pack (estimate) |
| --- | --- | --- | --- | --- | --- |
| core (in initramfs) | today's 37 modules plus mmc/sdhci (660 KB gz), ata_piix, virtio-blk, uhci/ohci, i2c-hid (392 KB gz for all of drivers/i2c), ext4 optional | 16 MB unpacked today | none | | +3 MB unpacked, +1 MB xz |
| wifi-intel | iwlwifi, iwlmvm (+ iwlmld for new chips) | 1.6 MB | linux-firmware-intel (138 MB, all Intel) | 138 MB | 1-3 MB: one or two firmware files per chip generation (7265 = 0.57 MB for both files). Select, never ship the package. |
| wifi-realtek | rtw88, rtw89, rtlwifi | 5.3 MB | rtw88 0.43 MB, rtw89 7.1 MB, rtlwifi 0.6 MB | 8 MB | 2-4 MB selected |
| wifi-broadcom | brcmfmac | 1.1 MB | linux-firmware-brcm 8.3 MB | 8.3 MB | 1-2 MB selected. Some Broadcom chips need firmware not redistributable; unknown which. |
| wifi-atheros-qca | ath9k, ath10k | 2.9 MB | ath10k 11 MB, ath9k_htc 0.06 MB, qca 3.1 MB | 14 MB | 1-3 MB selected (ath9k needs no firmware) |
| wifi-mediatek | mt76 family | 1.3 MB | linux-firmware-mediatek 38.8 MB | 38.8 MB | 1-2 MB selected |
| ethernet | e1000e, igb, r8169 (+rtl_nic 0.08 MB fw), r8152, ax88179, cdc_ncm, rndis, usbnet | about 3-4 MB (intel 2.4, realtek 0.14, usb 0.66) | rtl_nic, bnx2x if wanted | small | 1-2 MB; most need no firmware |
| tether | usb rndis/ncm/ipheth for phones | in the row above | none | | included above |

Budget rule proposed: the default release stays under about 70 MB total (v0.8.1 is 63.5 MB). Always-on packs add at most about 6 MB to the initramfs. Everything else is a separate optional file `alos/packs/<name>.pack` on the boot partition, loaded only when detection finds matching hardware. These numbers are estimates from package sizes; the real size is only known once a pack builder exists and has run.

### 2.3 Data-partition driver drawer
- A directory `ALOSDATA/drivers/` that the init scans before it loads anything. It may hold extra `.ko`, firmware files and a `packs/*.pack`. Rob or anyone can add one from another computer by copying files onto the stick.
- Trust: kernel modules run as root with full power, so a stick-supplied module is the biggest way to compromise the box. Rules: only packs whose SHA-256 appears in a signed list shipped inside the image are loaded automatically; any other file is listed on screen and loaded only if a human types y for that file. Memory and the vault are data, never loaded as code; this drawer is the one exception and is gated. The kernel itself is not signed or locked down today, so this protects against accidents and casual abuse, not a determined attacker with the stick. To be stated plainly in the README.
- Never wiped by `!forget`, same as memory and the vault.

### 2.4 Ethernet and USB tethering as fallback
- Detection loads any ethernet or tether driver that matches; the network step tries wired DHCP first when a link is up, otherwise WiFi, with the same human gate and https-only rules as v0.8.
- Phone tethering by USB (RNDIS/NCM on Android, ipheth on iPhone) needs no WiFi chip. The pack row above covers rndis/ncm; ipheth is not yet checked.
- A box with no working network can still run offline; `!hw` (new) prints the detected hardware and the missing drivers so the owner can fetch a pack on another machine and drop it in the drawer.
- Learning drivers from the internet: Alice may read driver documentation through the fetch gate, but she never downloads or loads code into the kernel by herself. A human adds packs (2.3).

### 2.5 Per-architecture builds
- x86-64 PCs: one image (this plan).
- Intel Macs: probably same image, but their WiFi is Broadcom, often needing firmware blobs and, on newer ones, a T2 chip that blocks this approach. Unknown.
- Apple Silicon and ARM boards (Raspberry Pi etc.): a separate build with a different kernel, boot chain and llama.cpp build. Not started; the Asahi route is hard and each board differs. Treated as a later roadmap item, not part of v0.9.
- 32-bit x86: not supported, no plan.

## 3. What is unknown
- Whether v0.8.1 association works even on the 7265 (first test pending).
- Which firmware files each module asks for in this exact kernel: found by running `modinfo -F firmware` over each module, not done yet.
- Real size of each pack, and whether the unpacked modules for detect-then-load fit the RAM copy plan on 4 GB machines.
- Whether Alpine's linux-lts has every chip's driver we want (it does for the ones in section 2.2 as far as `CONFIG_*=m` shows; presence of a driver does not mean it works).
- Redistribution terms of individual firmware files (the Alpine packages carry the licences; selecting files needs a licence review before we publish a pack).
- Timing cost of scanning devices and loading packs at boot, on a stick that overheats.
- Any machine other than the Chromebox. A support list should only name hardware someone actually booted.

## 4. Order of work (not scheduled)
1. After the v0.8.1 hardware test: add `!hw` and the boot "no driver for" lines (small, tells us what real machines lack).
2. Add mmc/sdhci, ata_piix, virtio and uhci/ohci to core, and an ethernet pack with USB ethernet and tethering (biggest value for the least size).
3. Detect-by-alias loader replacing the fixed list, with the build-time dependency check extended.
4. Pack builder in CI with per-module firmware selection and size report.
5. The signed drawer with the human gate.
6. Other WiFi vendor packs, then a tested-hardware list in the README, one line per machine someone booted.
