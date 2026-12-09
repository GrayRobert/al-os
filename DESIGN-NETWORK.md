# AL-OS v0.8: WiFi, read-only web and the secrets vault

Status: built, tested off-hardware as listed in section 6. NOT tested on the real Chromebox (Intel 7265) or with the 7B.

## 1. Why
The point of Alice is to learn skills beyond what the model already knows. That needs the internet. The Chromebox has no Ethernet
nearby, so the network has to be WiFi from a terminal-only boot.

## 2. WiFi pieces (what the image now carries)
- Kernel modules (all already in the pinned Alpine linux-lts 7.3.7, loaded by init in dependency order): rfkill, cfg80211, libarc4,
  mac80211, iwlwifi, iwlmvm, ccm, ctr, gcm, cmac, af_packet (DHCP). `build.sh` checks that init and the build agree.
- Firmware: iwlwifi-7265D-29.ucode.zst and iwlwifi-7265-17.ucode.zst from linux-firmware-intel-20261124-r0 (the kernel loads .zst
  files itself). The PCI IDs 095A/095B/08B1/08B2 are in the driver.
- Userland (Alpine v3.25 main, pinned by SHA-256): wpa_supplicant 2.12.1 and its libraries (libnl3, libssl3, libcrypto3, dbus-libs,
  pcsc-lite-libs), openssl 3.5.10 for checked https. BusyBox already has ip, udhcpc, ntpd and stty.
- Only WPA/WPA2 personal networks. No company (802.1X), hotel/captive-portal or open networks.

## 3. The vault (`alvault`, `src/vault/alvault.c`, Monocypher 4.0.2)
- File: `ALOSDATA/vault/vault.bin`. Header (magic, version, Argon2 settings, salt, nonce, length) is authenticated; body is
  XChaCha20-Poly1305. Key = Argon2id(master password, 16-byte random salt, 64 MiB, 3 passes). A fresh nonce on every save. Writes are
  atomic (temp file, fsync, rename). A vault is never overwritten by `init`.
- The master password is the first line of stdin, never a command-line argument. Secret values are the rest of stdin. Nothing is
  printed except `get` (the value) and `list` (names).
- What it protects: someone who finds or copies the stick cannot read the WiFi name or password without guessing the master password
  (Argon2id makes each guess cost about 64 MiB and a fraction of a second on this class of CPU, so a short or common master password
  is still weak). A damaged or edited file is detected, not silently accepted.
- What it does NOT protect: a running, unlocked machine (the details are in RAM while connecting and the shell holds them briefly);
  someone who watches you type; a weak master password; the fact that a vault exists; old copies of the ciphertext the flash may keep.
  A stolen stick plus the master password is a full loss. There is no recovery if you forget the master password (by design).
- The WiFi password goes to wpa_supplicant through a root-only file in RAM that is deleted as soon as the link is up. It is never an
  argument, never in the ledger, the model prompt, the memory database or any log. The ledger only says "network: connected".
- Default chosen: the WiFi details are remembered only inside the vault, and only if you choose a master password; Enter means do not
  remember, you are asked again next boot.

## 4. Web access for Alice (walls)
- Alice gets no socket. Her skills run as `nobody` with a short command list (no networking tools). Only her conscience, as root, fetches.
- `DO search | words` uses Wikipedia's search API (free, no key, answers programs). General search engines (DuckDuckGo, Bing, Mojeek)
  blocked or hid results from a program when tried, so v0.8 does not claim general web search.
- `DO fetch | https://address`: https only; no user names, ports, IP addresses or local names in the address; GET only (HTTP/1.0, so no
  chunking); certificate AND host name are verified against the CA bundle (an expired or wrong-host site is refused); redirects are
  NOT followed (Alice is told where it moved); only text types; 300 KB read cap; 1500 characters reach the model.
- A human approves every request: y once, or a for this site until power off. Default is ask every time (the safest option).
- Web text is untrusted data: shown inside a marked block, `DO ` is lowercased and chat-template markers are broken so a page cannot
  issue tool calls. It still can mislead the model into writing a bad skill; promote still needs a passing test and the walls and
  commandments are hash-checked, so the damage is limited, not zero.
- Every search and fetch is in the ledger (what, bytes, or why it failed). Actions count against the 12-action budget.
- The clock: certificate checks need the right date, so after joining WiFi init tries `ntpd -q` once (UDP to pool.ntp.org).

## 5. How to test it (Rob)
1. Flash the v0.8 image (same steps as before). Keep the memory partition.
2. At boot: type your WiFi name, then the password (hidden). When asked, choose a master password, type it twice.
3. Ask: "Look up on the internet what the Linux proc filesystem is." Alice should ask to search, you answer y, she answers from Wikipedia.
4. Reboot: you only type the master password; the WiFi connects. `!log` shows what she read.

## 6. Verified and not verified
Verified off-hardware: vault round trip, wrong password, tampering, header edits, no plaintext in the file (19 tests); the boot-time
network prompts and vault save/unlock/skip/mismatch flows with stand-in network functions; https fetch with certificate and host
checks against live sites using the exact Alpine openssl 3.5.10 and CA bundle that go in the image (good site 200, expired and wrong-host
refused); address rules; the search and fetch tools and the approval gate through the real init functions; the new prompt end to end
with a real Qwen2.5-Coder-1.5B stand-in on host (it searched when asked, and still built the CPU skill). The image build was NOT run
locally (CI does it); the shipped userland was checked by unpacking the same pinned packages and loading wpa_supplicant and openssl.
NOT verified: the Intel 7265 association (driver, firmware load, regulatory domain, 5 GHz), udhcpc and ntpd on that link, `read`
with echo off on the real console, the 7B choosing to search, and any of it on real hardware.

## 7. Revision proposed (design only): policy and firewalls instead of per-request approval

Rob (2026-12-06) does not want to approve every fetch or question. Section 4's human `y` / `a` gate on every request is to be replaced, in a later version, by the Gate and Courier split and the policy in DESIGN-ASK.md section 3: provider and host allowlist, https and certificate checks, outbound scrubber, length limits, quotas, a kill switch (`!net off`), a human-readable ledger (`!log`), untrusted wrapping with taint rules, and no skill promotion without tests. Fetching an unlisted host is allowed only when the human's own message contained it; standing additions are made once with `!allow host`. Query strings and fragments are stripped except for allowlisted search endpoints. v0.8.1 as published still asks for approval on every request; nothing in this section is built. Residual risks are listed in DESIGN-ASK.md section 3.6 and include paraphrase leaks that string matching cannot catch.


## Update v0.9
The y/a approval prompt described in section 4 is replaced by the Gate policy (see DESIGN-ASK.md section 3): allowlist, human-named hosts, https only, no raw IPs, scrubber for private terms/secrets/numbers, quotas, taint rule, kill switch `!net off`, ledger `!log`. Search goes through adapters (DESIGN-SEARCH.md): Tavily keyless, Context.dev keyless, Wikipedia floor.
