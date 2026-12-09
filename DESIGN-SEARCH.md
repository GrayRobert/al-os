# Web search options for Alice (research + design only, nothing built)

Date of research: 2026-12-06. Prompted by Rob's PDF "Free & Open-Source Search & AI Options" (from another AI). Every claim below was checked against the provider's page, a live call from the build sandbox, or is labelled otherwise. This extends DESIGN-ASK.md (Gate and Courier) and DESIGN-NETWORK.md.

## 1. The PDF, claim by claim

| PDF claim | Verdict | Evidence |
| --- | --- | --- |
| SearXNG: free, local, JSON API, no accounts | True for your own instance. Not true for public ones. | Docs: JSON must be enabled in `settings.yml`; an unset format returns 403 (docs.searxng.org/dev/search_api.html). I called 6 public instances from the sandbox with `format=json`: 2 returned an HTML page, 2 returned 429, 1 a bot "security check" page, 1 did not answer. None gave JSON. 6 is a sample, not a survey. |
| SearXNG "no quotas" | Misleading | The docs and mcp-searxng guide say upstream engines throttle or CAPTCHA the instance; a public operator controls formats, limits and logging. |
| OpenSERP: MIT, local REST API, DuckDuckGo/Bing/Ecosia | Partly wrong | License MIT is right. But it lists Google, Bing, Yandex, Baidu, DuckDuckGo, Ecosia and works by rendering results in a real headless browser (github.com/karust/openserp). That is scraping search engines, needs a browser, and does not fit a text-only initramfs. |
| YaCy: P2P, no signup, smaller index | True | yacy.net/faq; community notes say about 2-3 GB RAM per million documents and that default P2P search limits are low (1 search per 3 s for unauthenticated users). Java. Does not fit the Chromebox image. |
| ddgs: zero-infrastructure, gray area, rate limits | True, and not recommended | It scrapes duckduckgo.com; the project's issue tracker is full of ratelimit errors. The PDF itself says "gray area". Python library, not in the image. |
| DuckDuckGo Instant Answer API: official, keyless, JSON | Works, but nearly useless for search | I called `api.duckduckgo.com/?q=...&format=json`. "linux proc filesystem" and "raspberry pi 5 price" returned empty fields (and a stub "just_another_test" meta block). "hamster" returned a Wikipedia disambiguation entry with related topics. It is a topic-summary lookup, not web search. |
| Tavily, Firecrawl, Context.dev have keyless tiers with strict IP limits | True, but the limits are not published | Tavily: send header `X-Tavily-Access-Mode: keyless` to `api.tavily.com/search` and `/extract`; "free and rate-limited"; free key later gives 1,000 credits a month with no card (docs.tavily.com/documentation/keyless). Context.dev: `POST api.context.dev/v1/web/search` with no Authorization header; "rate limited and never billed", limits "can change" (docs.context.dev/keyless.md). Firecrawl: keyless "capped per IP address each day" (firecrawl.dev/blog/firecrawl-keyless-launch); its keyless server is an MCP server (`mcp.firecrawl.dev`), which AL-OS does not speak. I did not find numeric limits for any of the three. |
| Ollama + SearXNG replicates Google AI answers | Same idea AL-OS already has | Alice is a local llama.cpp model plus tools; Ollama adds nothing. What is missing is the search source. |

Live tests from the sandbox (same shape as what the Courier would send):
- Tavily keyless, query "what is the Linux proc filesystem", 3 results: worked. Returned JSON with url, title, a relevance score and a text excerpt per result (the first hit was Wikipedia's procfs page, the second linuxblog.io).
- Context.dev keyless, same query: worked. Returned URL, title and a one-line description per result; page text needs a key.
- Not tested from the real image: openssl POST, the 7B using the results, or the same calls from Rob's home IP (limits are per IP, and I tested from a datacenter IP).

## 2. Where each option fits (Gate and Courier)

| Option | Fit | Why |
| --- | --- | --- |
| Tavily keyless | Best primary web search | Plain HTTPS POST, JSON, excerpts already attached, so one call gives the 7B something to read. Free key (1,000 credits a month, no card, per Tavily's docs) as the upgrade, kept in the vault. |
| Context.dev keyless | Fallback search | Also plain HTTPS POST. Gives only title and description without a key, so it needs a second fetch to read a page (fine, via the Courier's fetch). |
| Wikipedia API (already in v0.8.1) | Keep | Free, stable, needs no commercial third party. |
| Firecrawl keyless | Skip for now | MCP transport, not a plain REST call from our side; same IP-cap model as the others. |
| DuckDuckGo Instant Answer | Skip, or later as a cheap "definition" source | Mostly empty. |
| SearXNG on his Mac or another PC | Possible later, not now | See 3. |
| SearXNG public instances | No | JSON is disabled or rate-limited on the ones I tried; operators log and can change anything. |
| SearXNG on the Chromebox itself | No | Needs Python and a stack of libraries, a bigger image and RAM that the 7B already uses. Not checked in detail. |
| OpenSERP, ddgs | No | Scrape search engines; browser or ToS risk. |
| YaCy | No | Java, RAM, poor index. |

Courier changes this needs (also needed for `DO ask`): https POST with a JSON body and a fixed header set; per-provider adapters (host, path, request shape, how to read the reply) so Alice never chooses hosts; fallback order Tavily, Context.dev, Wikipedia; each call goes through the same Gate: scrubber on the query text, length cap (200 characters for a search query), quotas, ledger line, kill switch.

What the search providers learn: the query text and the stick's public IP, from a commercial company whose terms and retention I did not read. Keyless means no account, not private. The scrubber is the only thing that stops her sending a private fact in a query. Rob should read Tavily's and Context.dev's terms and privacy pages before we ship keyless search as a default; I did not.

Result text is third-party page text and is the main prompt-injection channel: wrapped as untrusted, capped to 1,500 characters, "DO " neutralised, tainted-turn rules from DESIGN-ASK.md section 3.4 apply. Search engines return pages anyone can write, including hostile ones.

## 3. SearXNG on his own machine: could it work?
- On a Mac with Docker, SearXNG is a normal container with JSON switched on in `settings.yml` (docs: "Requesting an unset format will return a 403"). Its queries would go out from his home IP, which is likely better treated by engines than datacenter IPs, but it still gets throttled or CAPTCHA'd by upstream engines, and it only works while the Mac is on and on the same network as the Chromebox.
- It breaks two Gate rules on purpose: the Courier would have to reach a private LAN address, and (unless TLS is set up with a pinned certificate) over plain http. Current walls refuse IP addresses, local names and http. Making that safe needs an explicit "home hub" exception for exactly one configured host, with a pinned fingerprint if https, and the Courier still sending only the scrubbed query. This is real work and a new trust boundary, so I recommend later, only if the keyless services prove unreliable.
- It is also a bigger setup burden for Rob: a machine that must stay on, Docker, config.

## 4. Recommendation
1. v0.9 search, in this order: Tavily keyless, then Context.dev keyless, then Wikipedia. One adapter per provider in the Courier; the Gate decides the order and trips the kill switch on repeated failures or 429s.
2. When Tavily's keyless cap hits, tell Rob once and offer the free Tavily key (1,000 credits a month, no card); he creates it on their site and types it into the vault. Never block silently.
3. Keep `DO ask` to Groq as designed. Search gives sources; ask gives explanations.
4. Keyless services are marketing offers and can disappear or tighten. The adapter list and the ledger make a failure visible, and Wikipedia stays as the floor.
5. Not now: SearXNG anywhere, OpenSERP, ddgs, YaCy.

## 5. Unknown
- Numeric keyless limits for all three services; behaviour from Rob's home IP; what happens at the cap (Tavily says it returns plain-language instructions; Context.dev returns an error message).
- Terms of use and retention for the keyless tiers (not read).
- Whether search excerpts are short enough and relevant enough for the 7B to use well.
- Any of this on the real Chromebox; POST through the image's openssl.
- Whether the keyless offers still exist when v0.9 ships.

## 6. Sources (read 2026-12-06)
- https://docs.tavily.com/documentation/keyless
- https://docs.context.dev/keyless.md , https://www.context.dev/blog/web-search-and-scrape-without-an-api-key
- https://www.firecrawl.dev/blog/firecrawl-keyless-launch , https://docs.firecrawl.dev/mcp-server/keyless
- https://docs.searxng.org/dev/search_api.html , https://searx.space/ , https://github.com/ihor-sokoliuk/mcp-searxng/blob/main/docs/public-searxng-instances.md
- https://github.com/karust/openserp
- https://yacy.net/faq/ , https://community.searchlab.eu/t/getting-results-searches-outside-my-own-crawls/3402
- https://github.com/deedy5/duckduckgo_search/issues/290
- Live calls: api.duckduckgo.com, api.tavily.com/search (keyless header), api.context.dev/v1/web/search, six public SearXNG instances, all from the build sandbox.

## Decision record (Rob, Monday 7 December 2026, 13:07)
Rob accepted using the keyless Tavily and Context.dev search services even though they see the query text. The Gate's default allowlist stays as shipped in v0.9.2 (he did not ask to change it). Residual risk is unchanged: a paraphrase of private information or a slow drip of small queries can still leave the machine. "DO ask" (a keyed AI provider) is still not built and needs his provider choice and a key.
