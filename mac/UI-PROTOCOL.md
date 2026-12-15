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

## Network policy: the window is a guarded reader

The Gate approves only the URL Alice asked for, and only its text comes back to her. A real
browser makes many more requests than the one that was approved, and two of those cannot be
stopped with public WebKit API while the web view loads remote pages directly:

- WebKit pre-connects to the server before the navigation policy check runs
  (bugs.webkit.org 204992), so even a refused navigation has already touched the network.
- Pages can still trigger DNS lookups for arbitrary hosts with <link rel=dns-prefetch>; the
  privacy-invasive kinds were removed from macOS WebKit in 2025 but the standard tag remains
  (bugs.webkit.org 285744), and content rules do not govern it.

So v1 is a guarded text-fetch-and-render reader, and the web view never loads a remote URL:

- The app fetches the Gate-approved URL itself (URLSession, https only, ephemeral session, no
  cookie storage, 25s timeout, one request). Redirects are handled one hop at a time by the app:
  https and the exact same host, at most 3 hops, otherwise the load stops and the window answers
  ERR naming the host that tried to widen the path. That mirrors the plain fetch path, which
  never follows redirects; Alice may then ask for the new address through the Gate.
- The returned HTML is never rendered. The reader extracts the page's text and links, escapes
  every byte of it, and constructs the document the window shows from its own fixed template
  (headings, paragraphs, a links section with absolutised addresses). The constructed page is
  rendered with loadHTMLString, so the web view has no remote base URL at all.
- The web view is quarantined: JavaScript disabled, data store non-persistent, no autofill, no
  script message handlers, no user scripts. Its navigation delegate refuses every request except
  the local render; a link the human clicks is resolved to an absolute https URL and goes back
  through the app fetcher as a human-named host (which the Gate has always allowed), with the
  current URL always visible.
- A compiled content rule list (mac/content-rules.json, child-document and every subresource
  type blocked) stays attached as a second layer, in case a load path is ever missed. It is a
  backstop, not the enforcement: if the SDK rejects any rule the build fails and the rule set is
  fixed, never thinned to get a green build.

Result, as designed: the fetcher issues one request per approved page (redirect hops counted and
capped), to the approved host only; no subresources, no nested documents, no speculative DNS or
preconnect, nothing persisted. The fixture tests in mac/BROWSER-ACCEPTANCE.md measure what
actually leaves the machine; until they run on the CI Mac these are expectations, not promises. A page that needs
scripts to show its text answers "the page had no readable text" and Alice can fall back to
DO fetch. Deliberate, and revisited only with Rob.

The fixtures that prove these rules, and the check-off list for step 2, live in
mac/BROWSER-ACCEPTANCE.md. Real browsing waits until every line there passes on a CI Mac.
