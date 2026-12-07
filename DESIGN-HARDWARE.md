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

## 6. Testing: compatibility by machine, acceptance on Rob's box

Rob (2026-12-06): his Chromebox is for acceptance testing, not for finding compatibility bugs. Compatibility has to be tested automatically, and the parts that cannot be automated have to be covered by reports from many real machines. This section is design plus two prototypes; what is run and what is not is stated in 6.7.

### 6.1 Layers
| Layer | What it proves | Status |
| --- | --- | --- |
| L0 mechanics | memory engine (38 tests), vault (19 tests), init flows against a real small llama and a fake network, on a host | exists, runs by hand |
| L1 image lint | the published image has every file, every module init loads, what vfat needs, the right version, the network tools and firmware, a valid init | prototype `tests/image/lint_image.py`, run here against v0.8.1 and v0.7.1 |
| L2 QEMU boot matrix | the real image boots through its real bootloader on emulated hardware and reaches the greeting with the data partition mounted | prototype `tests/boot/qemu_boot.py`, engine tested, QEMU command lines never run |
| L3 QEMU guest scenarios | skill loop, vault round trip, fetch/ask/search Gate against a mock server, WiFi stack against a virtual radio | design only |
| L4 hardware reports | real chips, firmware, real GPU and console on many machines | design only (`hwreport`, matrix) |
| L5 acceptance | Rob's Chromebox: does the thing work for a person | by hand, as now |

### 6.2 L2: QEMU on GitHub Actions
- Runner: ubuntu-24.04 with `qemu-system-x86`, `ovmf`, `mtools`, `dosfstools`. KVM: GitHub public-repo runners expose `/dev/kvm` (after a udev rule) per community reports (determinate.systems blog on KVM in Actions; an iii-hq PR moving VM tests to public ubuntu-24.04 with KVM). Not verified for this repo; without KVM QEMU falls back to software emulation, which is much slower, so timeouts must be generous and the 7B is never booted in CI.
- What is booted: `sh mktemplate.sh serial` already builds a test variant of the same image (same kernel, initramfs and alos/ files) whose boot entry adds `console=ttyS0,115200` and `almodel=/bootmedia/model/test.gguf`. It is a v0.5 relic; it still needs updating and `build.sh` does not build it today. The harness would add it to the CI build as a second artifact, never as a release asset.
- Matrix (pairwise, not the full cross product): BIOS+USB+e1000, UEFI+USB+virtio-net, BIOS+SATA+rtl8139, UEFI+NVMe+e1000, UEFI+SATA+virtio-net, BIOS+NVMe+virtio-net (the harness takes `--firmware bios|uefi --boot usb|sata|nvme --nic ...`). Each boots the image from the emulated disk with a second blank FAT disk labelled ALOSDATA, then plays a scenario over the serial console.
- Stand-in brain: the image would need two small test hooks in `src/init` that do not change release behaviour: `allama=PATH` (use a scripted stub instead of `llama-completion`) and a test marker that skips the 4 GB RAM-copy path. The stub is a shell script with canned replies, so L2/L3 test the machinery (safe workspace, ledger, generations, gate, memory), not model quality. A real-model smoke test (the 0.5B model, about 400 MB download) can run nightly and only checks that llama.cpp loads and answers; it proves nothing about the 7B.
- Scenarios (first set): greeting reached; data partition mounted and memory ON; no data disk (runs without memory, prints the message); then in L3: blank data disk gets what init does today (to be checked in the code before asserting), a skill is built and run in her safe workspace, `!forget` leaves memory and vault alone, vault set/get round trip across a reboot (second boot of the same disk), fetch/ask/search refused offline and refused for http/IP/unlisted hosts.
- Mock server for L3: a small https server on the runner with a throwaway CA; the CA is added to the test copy of the initramfs `ca-certificates.crt`, QEMU user networking gives the guest DNS and a route to the host, and a runner `/etc/hosts` line maps a test hostname to the host address. This is plausible but untested. It exercises the same openssl path the real fetch uses, with certificate checks on (expired and wrong-host certificates from the mock must be refused).
- WiFi in QEMU: the kernel has `CONFIG_MAC80211_HWSIM=m` (read from the 7.3.7 config), a virtual radio. With a test build that adds that module plus hostapd inside the guest, `wpa_supplicant`, DHCP and ntpd could be driven end to end. That tests cfg80211, mac80211, wpa_supplicant and our init code. It does not test iwlwifi, firmware or any real radio. Design only, not tried.

### 6.3 What QEMU cannot prove
Real WiFi chips and their firmware (regulatory domains, 5 GHz, power save, firmware crashes); real GPU and console behaviour, framebuffer handoff on odd firmware; real USB controller quirks; SD/eMMC controllers; real firmware (BIOS/UEFI) bugs, including ChromeOS-style legacy boot; heat and timing on a slow stick; the 7B's speed and quality; suspend/power buttons; anything about audio, Bluetooth, touchpads. QEMU passing means "the software is internally consistent on emulated standard hardware", not "this PC works".

### 6.4 `hwreport`: reports from real machines
A command Alice's conscience runs (`!hwreport`) that writes `ALOSDATA/hwreport.txt` and prints it. Contents, all read from the running system: AL-OS version and image sha; kernel; BIOS or UEFI (`/sys/firmware/efi`); DMI vendor, product and BIOS version (not serial numbers or UUIDs); CPU model, RAM; every PCI and USB device (vendor:device, class, bound driver or "NONE"); loaded modules; storage devices and which one is the boot stick; network interfaces and state (no MAC addresses, SSIDs or IP addresses); firmware load lines and driver errors from the kernel log; boot-stage timings; and a self-test summary (`!selftest`: memory round trip, vault round trip, safe workspace, offline refusal) with pass or fail per item. It never includes memory contents, the ledger, the vault or WiFi details. The text is shown before it is saved. The owner copies the file off the stick on another computer, or photographs the screen, and files it.

### 6.5 Hardware matrix with community results
`HARDWARE.md` in the repo: one row per report: machine and model, CPU, boot mode, storage type, WiFi/ethernet chip, AL-OS version, what worked (boots / memory / network / WiFi), link to the report, date. Rows come from a GitHub issue template that asks for the `hwreport` text; a maintainer adds the row. Status words are kept apart: **emulated** (passed L2 in CI), **reported working** (a person on real hardware reported it), **reported broken** (with the failing device from the report), **untested**. Nothing is called "supported" without a real report. Rob's Chromebox is the first row once v0.8.1 is tested.

### 6.6 Would this session's failures have been caught?
- v0.7.1 "FAT-fs: IO charset ascii not found", rescue shell. L1: caught. I ran the prototype lint on the published v0.7.1 image and it fails `nls_ascii is loaded before vfat mounts` (the kernel's default FAT I/O charset is ascii and codepage 437, read from the config), and passes on v0.8.1. L2: expected to catch it (the same kernel and init would fail to mount the boot or data partition in QEMU and never print the memory line), but that is an inference, not run.
- v0.8.0 missing `alos/alvault`: CI caught it already via the build.sh check, after the tag was pushed. L1 would catch it on the published image too, but the root cause is that the file list is written in several places (`build.sh`, `mktemplate.sh`, now `lint_image.py`). Fix: one list in one file that all of them read.
- Stale image flashed (prepare.sh used a cached older image): L1 `--version` and `--sha256` compare the image with the tag and the published sha; the lint run on v0.7.1 also shows its version file says "Al OS v0.7", which is how a v0.7.1 tag could be mistaken for another build. A CI step that runs `prepare.sh` in a fresh clone and lints what it produced would catch a stale cache. Not written. Also `prepare.sh` should print the version and sha it is about to flash.
- Not caught by any automated layer here: the earlier hardware-only findings (real console behaviour, real USB stick overheating, real-model behaviour).

### 6.7 What exists and what was run
- `tests/image/lint_image.py`: run here on the published v0.8.1 (all checks pass) and v0.7.1 (fails on alvault absent, version string, nls_ascii). Note the file list is today's list, so older images legitimately fail the alvault check.
- `tests/boot/qemu_boot.py`: the expect engine was run against a fake console (pass case, and a timeout case that prints the last console lines, including the FAT charset error). The QEMU command lines, OVMF path, device options, the test boot entry and the data-disk handling were not run: QEMU is not installed where this was written.
- `.github/workflows/boot-test.yml`: manual trigger, lint only. Not yet run in Actions.

### 6.8 Order of work
1. Run `lint_image.py` inside `build-image.yml` before the release is published (cheap, runs now). Single file list for build.sh, mktemplate.sh and the lint.
2. Prepare.sh stale-cache check and version/sha print.
3. First QEMU job: serial test image, `allama` stub hook, BIOS+USB+e1000, scenario "greeting", on KVM. Fix whatever the first real run shows; none of the QEMU details are trusted until it runs.
4. Widen to the six-way matrix and the no-data-disk scenario.
5. L3 scenarios: skill loop with the stub, `!forget` safety, vault across reboot, Gate against the mock https server; then the hwsim WiFi stack test.
6. `!hwreport` and `!selftest` in init, `HARDWARE.md`, issue template.
7. Nightly real-model smoke with the 0.5B.
8. Detect-then-load and packs (sections 2.1 to 2.4) are tested against this matrix before any release.

### 6.9 Unknown
- Whether KVM is available to this repo's runners; how long a boot takes under emulation; whether the Alpine kernel boots under QEMU's UEFI firmware the way it does on real UEFI (the image has a UEFI entry; v0.7.3 booted on the Chromebox, whose boot mode is not recorded here).
- Whether the serial test image still builds.
- How many community reports we will get; the matrix is only as good as the people who send them.
