# AL-OS window mode protocol (version 1)

When `AL_UI=1` is in the environment, `src/init` speaks a framed line protocol on its stdin/stdout
instead of a plain terminal. The Mac window (Alice.app, step 2 of the window-mode build) is the other
end. Everything is one line. Text is printable ASCII on the wire; the window handles display.

## Engine to window

- `AL:SAY:<text>` — status and narration that a terminal would have printed wrapped (boot banner,
  Gate notices, consent questions, verbose step lines).
- `AL:STATUS:<text>` — transient state, currently `thinking` while the language core runs.
- `AL:REPLY:<text>` — Alice's final answer for a turn. This is the chat message.
- `AL:READY:<text>` — sent once after the greeting; the window may enable its input box.
- `AL:BROWSE:<id> <url>` — Alice asked to open a page (Gate already approved it). The window
  navigates its built-in browser to the url and answers with a BROWSE-RESULT frame. Only one browse
  is open at a time; the window holds chat input until it answers.
- Any line without the `AL:` prefix is display text for the chat view (banners from before window
  mode existed, `!command` answers, trap and shutdown messages). It can never be mistaken for a frame.

## Window to engine

- A plain line: what the human typed, exactly as a terminal would deliver it (including `!commands`).
- `AL:BROWSE-RESULT:<id>:OK:<text>` — the page's readable text, one line, capped by the window.
- `AL:BROWSE-RESULT:<id>:ERR:<reason>` — navigation failed; the reason is shown to Alice as the
  tool error.

## Notes

- Passwords (vault master password) arrive as plain lines too, because the engine reads them from
  the same input. The window collects them in a password field, never echoes them into the chat
  view, and never logs them. This matches the terminal, where readsecret reads from the same tty.
- The engine ignores anything that is not a BROWSE-RESULT while a browse is open (each ignored
  line is written to the ledger).
- EOF on stdin ends the session, like a closed terminal: no final save is promised.

## Trust boundary

The pipe carries two kinds of text with different trust: control frames (the engine's own AL:
frames, the window's BROWSE-RESULT) and content (model output, page text, what the human types,
memory and ledger dumps). The rules that keep them apart:

Engine side (enforced in src/init):
- Model output only ever leaves inside REPLY and SAY frames, and uif() collapses every newline and
  strips non-printables, so content cannot grow a new wire line and cannot forge a frame.
- Memory and ledger dumps (!memory, !log) are indented before printing, so a stored line that
  starts with "AL:" can never appear at the start of a wire line.
- A chat line that starts with "AL:" is never valid input. The engine drops it before the human's
  !command handling and before the model sees it, and writes the drop to the ledger.
- A BROWSE-RESULT only satisfies the one browse that is open: the id must match, anything else is
  ignored and logged. A browse that is not answered within 60 seconds fails as a tool error.

Window side (must be built and verified in step 2, before any real browsing):
- Page text is sent as exactly one line with all control characters stripped. If page text could
  carry a newline onto the wire, each extra line would arrive as chat input. This is the one
  injection the engine cannot defend alone, so the window's text extraction is a security part.
- The window never forwards a chat-box line that starts with "AL:". (The engine drops them too;
  two layers, because a hostile page could try to talk the human into pasting one.)
- One browse at a time: chat input is held until the open BROWSE is answered.

## Network policy: what the window may load

The Gate approves only the URL Alice asked for, and only its text comes back to her. A real
browser makes many more requests than the one that was approved: server redirects, page-script
redirects, stylesheets, scripts, images, fonts, beacons, fetches. The rule for v1 is the strict
one: the window is a reader, not a general browser.

- The window loads the main document ONLY. A content rule list (mac/content-rules.json) blocks
  every subresource type: scripts, images, stylesheets, fonts, media, fetches, beacons, popups.
  No background request leaves the machine, so permitted network access cannot grow past the one
  Gate-approved host. A page that needs scripts to show its text will answer "the page had no
  readable text"; Alice can then fall back to DO fetch. Deliberate, and revisited only with Rob.
- Every main-frame navigation is checked, not just the first: https only. file:// and every other
  scheme are refused by the window before any load starts, so web content can never reach local
  files.
- A redirect to another host stops the load and the window answers ERR naming the new host. This
  mirrors the plain fetch path, which never follows redirects. Alice may then ask for the new
  address, which puts it through the Gate like any other request.
- A same-host https redirect is followed and the final URL is reported back with the page text.
- A link the human clicks is the human naming a host, which the Gate has always allowed; the same
  https and redirect rules apply, and the window shows the current URL at all times. Alice-initiated
  navigation stays Gate-checked.

Isolation rules, so no web content reaches files, credentials or control frames:
- The web view's data store is non-persistent: cookies, storage and cache live only while the
  window is open. Nothing from a page survives the session or reaches the stick.
- No autofill, no password suggestions, no script message handlers, no user scripts: there is no
  bridge from page JavaScript into the app, and the app's secrets (vault password, API key) are
  never handed to the web view.
- The only thing that crosses from the page to the engine is extracted text, sent as exactly one
  line with all control characters stripped, capped in length. Page content can never write a
  control frame.

The fixtures that prove these rules, and the check-off list for step 2, live in
mac/BROWSER-ACCEPTANCE.md. Real browsing waits until every line there passes on a CI Mac.
