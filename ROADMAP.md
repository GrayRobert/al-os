# AL-OS roadmap

## North star
The end goal is an AI-first OS that does not know its purpose, but can be given one, and builds the
skills it needs to fulfil it. That can sound scary, so the job is to make sure it follows a set of
rules and that we have alignment. Alignment here comes from enforcement outside the model (the walls,
the kill switch, the ledger), not from trusting what the model says.

Where AL-OS (the model is called Alice) is going. Each stage is small enough to build and boot on its own,
and each ends with something you can do with him that you could not do before.

The big picture: right now Alice can think and run a few tiny skills. To be useful out of the box he
needs to reach the world, know what to do once he is there, and let you talk to him from anywhere.
The tricky part is doing that without breaking the thing that makes him trustworthy: the hard walls.

## Stage 0: v0.5, done
Boots from a USB stick, loads the language core, talks, runs skills inside hard walls, you hold the
kill switch. Booted and answered on a real Chromebox.

## Stage 1: v0.6, memory and manners (built, being booted)
- ALOSDATA partition: Alice keeps preferences, notes and learned skills across reboots.
- Five directives, the fifth being "never make things up, say when you do not know".
- Output wraps to the screen, a "loading my language core" notice, a thinking indicator.
- A true one-line origin, so he stops inventing one.

## Stage 2: v0.7, memory that works like a mind, and room to grow (built, untested on the real stick)
A graph memory on ALOSDATA (SQLite, one small static program `almem`): spreading-activation recall, Hebbian strengthening, forgetting by disuse, sleep consolidation, facts that supersede without erasing, and a static Lua 5.4 for Alice's later self-written code. Alice's core rules stay outside anything it can edit. Design: DESIGN-MEMORY.md. Honest status: MEMORY-STATUS.md.
Later, not in v0.7: policy generations with an eval gate (v0.7.1), image memory and a camera that recognises you with your consent (after skills), a bigger machine (see DESIGN-MEMORY.md section 18).

## Stage 2b: v0.8, WiFi, read-only web and a secrets vault (built, untested on the real Chromebox)
The Chromebox has no Ethernet nearby, so the first network is WiFi (Intel Wireless-AC 7265, iwlwifi driver, two firmware files).
- At boot Alice's OS asks for the WiFi name and password (the password is hidden as you type). Enter skips it and stays offline.
  `!wifi` connects later; `!wifi forget` removes the saved network.
- Secrets vault: the WiFi details can be remembered in `ALOSDATA/vault/vault.bin`, encrypted (Argon2id key from a master password you
  type at boot, XChaCha20-Poly1305). Nothing secret goes in a log, the ledger, memory or Alice's prompt.
- Two read-only tools for Alice: `DO search | words` (Wikipedia's search, which answers programs) and `DO fetch | https://address`.
  https only, GET only, size capped, certificate and host name checked, no redirects followed, no IP addresses or local names,
  and you approve every page (y = once, a = this site until power off). Web text comes back marked as untrusted data.
- Done when: you ask her to look something up, she asks to search, you approve, she answers from the page, and `!log` shows what she read.
- Not in v0.8: general web search engines (they block programs), logging in to sites, downloads, WiFi for companies or hotels.

## Stage 2c: v0.9, the Gate, search and automated boot tests (built; CI and Chromebox pending)
The Gate replaces per-request approval; search adapters; `!hwreport`, `!selftest`; image lint and a QEMU boot matrix in CI.

## Stage 3: v0.10, soft skills (was v0.8, then v0.9) (knowing what to do with the access)
Access without know-how is just a cable. A small set of built-in skills, each one a short script with
a one-line description he can read:
- search (via a public search or a configured one), read a page and summarise it, check a
  fact against two sources and say if they disagree.
- time, weather, news headlines, a calculator, unit conversion.
- notes and reminders kept on ALOSDATA.
- "I do not know, here is what I would check" as a first-class answer, wired to directive 5.
- Skills are plain files on ALOSDATA, so you can add your own and he can propose new ones for you
  to approve.

## Stage 4: v0.10, talk to him from anywhere (was v0.9; the number is a placeholder, not decided)
A secure remote door, so you can chat like we do now, without sitting at the screen.
- First: SSH. Key-only, no passwords, one forced command that drops you into the same chat he has on
  the console, with the same ledger and the same kill switch.
- Then: a message bridge (WhatsApp, Signal or Telegram, whichever has the least awkward secure
  path). It must be an outbound-only connection from him, so nothing needs to be opened on your
  router.
- Allow-list of who may talk to him. Anyone else gets silence.
- `!kill` works remotely too.

## Stage 5: v1.0, usable out of the box
- First-boot wizard: Wi-Fi, who it talks to, the write-to-stick checks.
- Wi-Fi support (firmware blobs are the awkward part).
- Updates: he tells you a new image exists, you decide.
- A "what did you do today" summary from the ledger, in plain words.

## Ideas parked for later (not scheduled)
- Ephemeral language core: throw the model away and reload it each time, persisting only his memory,
  perhaps in a graph-style store so he can link people, places and facts instead of keeping a pile of
  notes.
- A smaller, faster language core for older machines, and a bigger one when the hardware allows.
- Voice in and out.
- Several Als on one network, talking to each other (with a ledger on both sides).
- Sensors and a bit of hardware: a webcam, a GPIO pin, a printer.
- Skills that write skills, reviewed by you before they go live.
- Startup warm-up (idea from the owner): shipped in v0.7.3 as a background warm-up during the greeting, together with a RAM copy of the language core (falls back to reading it from the stick). It is untested on hardware. Still open: a loading animation or notice.
- Automatic sleep: memory consolidation runs by itself when he has been idle for a while and every N turns, so nothing has to be typed. The manual !sleep command stays for testing.
- A clean ASCII art UI to replace the verbose boot and debug output (idea from the owner): a tidy screen for normal use, with the chatty output kept for the debug entry.

## Where this bumps into the walls (honestly)
Today's hard walls are: 12 actions, 3 seconds per test, 4 MB workspace, no network card, skills run
as an unprivileged user, and a session timer. Some of the stages above lean on them:
- **"No network card."** Stage 2 changes this wall on purpose. The honest version is: the wall
  becomes "network is off unless you switch it on, and only HTTP GET is allowed". The boot banner and
  the wall hash have to say so, so you can see it changed. Enforcement lives outside Alice, in the
  kernel and firewall rules set by init before he can run anything: block everything except outbound
  port 80/443 from one dedicated fetch user.
- **Unprivileged skills.** A fetch skill needs the network; ordinary skills should not. So only the
  fetch tool gets network access, through its own user, and all other skills stay offline.
- **3 seconds per test and 12 actions.** Slow web pages and multi-step tasks will hit these. Better to
  raise them per skill, in the skill's declared limits and visible in the ledger, than to loosen
  them globally.
- **Remote chat.** A remote door is a new way in. Stage 4 keeps the kill switch and ledger identical on
  both doors, and the allow-list lives in the boot image or on ALOSDATA, never in anything Alice can edit.
- **Directives.** More power means directive 3 (nothing irreversible without asking) matters more.
  Anything beyond read-only network access, such as POST, sending messages as you, or spending money,
  should need a yes from you each time, shown plainly.
- **Truthfulness.** A small model fed web pages will sometimes repeat what is on the page as if it were
  fact. The soft skills should make him quote where something came from, and say when he could not
  check it.

Rule of thumb for every stage: a wall can move, but only in the open. The banner, the wall hash and the
ledger always show the walls as they really are.
