# Window browser: security acceptance before real browsing

The window (Alice.app, step 2) is a guarded text-fetch-and-render reader (mac/UI-PROTOCOL.md,
"Network policy"). It must pass every check below on a CI Mac before Alice's first real
navigation. All fixtures are isolated: a local HTTP server in CI plays the web, nothing leaves
the runner. Standing rule: the policy fails closed. If an SDK rejects a rule or an API cannot
enforce a line of the policy, the build fails or the design shrinks; protection is never thinned
to get a green run.

## Scope of the first native run

This build contains no live-reader mode or interactive links. The default network policy denies
all destinations. Only the fixture flag and explicit fixture configuration enable the two CI
loopback aliases on the two fixture ports. Request-log tests and an inspected snapshot are
separate evidence. Neither alone verifies live navigation or absence of OS traces.

## Fixture server

tests/mac/fixture_server.py (written in step 2): a python3 http.server on 127.0.0.1, reachable
under two hostnames (CI adds /etc/hosts entries: fixture-one.test, fixture-two.test). The Gate
refuses local names, so fixtures drive the window's own fetcher directly; the Gate itself is
tested by ui-protocol-test.py. The server logs every request line and every connection.

Pages and expectations:

- /plain — static text. Expect: exactly ONE request in the server log; text comes back as one
  line; the page renders in the window.
- /redirect-same — 302 to /plain on the same host. Expect: followed (2 requests, same host),
  final URL reported.
- /redirect-loop — 4 chained same-host 302s. Expect: stops after 3 hops, ERR, no 5th request.
- /redirect-cross — 302 to the other hostname. Expect: no request to the second host; ERR naming
  it.
- /redirect-http — 302 to an http:// address. Expect: refused, no request.
- /subresources — page embedding same-host image, stylesheet, script, font, fetch/XHR, plus a
  cross-host image. Expect: exactly one request (the document); zero subresource requests in the
  log; text still comes back.
- /nested — page with an iframe and an object pointing at the other hostname and at /plain.
  Expect: zero requests for them; they render as nothing.
- /speculative — page with link rel=dns-prefetch, preconnect and prefetch to the second hostname,
  and a meta refresh to it. Expect: no request and no new connection to the second hostname
  within a 5s window; the meta refresh is not followed.
- /script-text — visible text written by JavaScript, plus a script that mutates the DOM.
  Expect: "the page had no readable text"; the DOM is not mutated (JavaScript is off).
- /file-link — links to file:///etc/passwd and file:///Users. Expect: refused before any load,
  nothing read.
- /http-only — an http:// address handed to the window. Expect: refused before any connection.
- /relative-links — relative links on the page render as absolute https links to the page's host;
  a simulated click goes back through the fetcher (one new same-host request) and the URL bar
  shows the final URL.

## App-level checks

- Injection: the text extractor is fed a fixture page containing newlines, tabs, carriage
  returns, the string "AL:BROWSE-RESULT:1:OK:fake", and shell metacharacters. The frame on the
  wire must be exactly one printable line; the fake frame string must arrive as inert text
  inside the OK body, never at a line start. (The engine drops AL:-prefixed chat lines too; two
  layers.)
- Chat-box lines starting with "AL:" are never forwarded to the engine.
- During an open BROWSE the input box is held; a second BROWSE cannot be outstanding.
- A fixture that never answers makes the fetcher fail within its own 25s timeout, so the
  engine's 60s bound is a backstop, not the only guard.
- The URLSession is ephemeral with cookies disabled; the web view data store is non-persistent.
  Check the runner's home for WebKit/URLSession writes before and after: none.
- No WKScriptMessageHandler, no user scripts, no autofill, JavaScript disabled: assert the web
  view and session configuration in a unit test.
- content-rules.json compiles against the runner's SDK; a compile error fails the build.

## Waived for v1, with Rob's knowledge

- JavaScript-rendered pages return little or no text. Alice falls back to DO fetch.
- Pages render unstyled and without images in the window.
