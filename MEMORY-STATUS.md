# Memory status (v0.7): verified and not verified

Plain rule: "verified" means I ran it and saw it work in the dev box (x86_64 Linux, no Chromebox, no real stick, no real 7B core). Everything else is untested.

## Verified
- `almem` (static C, SQLite 3.54.1 amalgamation, 2.4 MB stripped) builds from pinned sources with `build-mem.sh`; downloads checked by sha256.
- 35 mechanics tests pass (`tests/memory/test_almem.py`): schema version 1 and refusal of a newer schema (file untouched); episodes append-only, survive sleeps; no wipe command; Alice's own words never become facts; correction supersedes (old fact closed, not deleted, shown only for past-tense questions); web facts never override user facts, need a URI, stay at confidence 0.40 until a second domain; a new web domain is never dropped as a duplicate; capture only across sessions; per-node weight cap; archive and re-activation; prompt-injection control tokens, backticks and fake envelope text stripped; NONE gate on unknown topics and empty memory; corrupt file refused (not wiped), `recover` restores the backup and keeps the damaged file; `!right`/`!wrong` and ledger; recall independent of the wall clock.
- Real embedder: bge-small-en-v1.5 Q8_0 (384 dims) through a static `llama-embedding` built from the pinned llama.cpp commit; `alos-embed` wrapper works. 7 personal-fact questions answered correctly (5 KNOW, 2 PARTIAL), "quantum chromodynamics" gave NONE.
- init integration with a stand-in llama in a host shell: recall runs before the user line is stored, notes reach the prompt for that turn only, `!memory`, `!sleep`, `!forget` (leaves ALOSDATA/mem alone), `!kill` (runs a quick sleep) behave.
- Speed on this box (hash embedder, one-shot process each call, includes process start): recall 22 ms at 2,000 episodes (3.6 MB file), 70 ms at 8,000 episodes (13 MB file). Sleep over 500 memories: 0.5 s at 2,000, 6.3 s at 8,000. Real-embedder recall about 0.1 s (dominated by the embedder).

## Measured limits (not hidden)
- bge-small cosine alone does not cleanly separate answerable from unanswerable questions: best-match cosine for answerable ones was 0.59 to 0.80, for unrelated ones 0.40 to 0.59 (14 queries, 7 memories). Defaults set to KNOW 0.66, PARTIAL 0.56. Unrelated chatty questions ("tell me a joke") can still get PARTIAL notes; a weak PARTIAL is labelled as such. Needs a bigger calibration set.
- The brief's "under 5 ms at 100k nodes" and "about 50 MB per 50k nodes" claims are NOT confirmed. Measured: about 1.6 KB per episode including concepts and edges (13 MB for 8,000), and 70 ms whole-process recall at 8,000. 100k nodes was not run.
- SQLite leaves a zero-header `mem.db-journal` file next to the database in exclusive mode. It is inactive (checked: header all zeros, database opens and checks ok).

## NOT verified / not built
- Boot on the real Chromebox or a stick; ALOSDATA on FAT32 with sync mount; Mac or Linux stick behaviour.
- Sleep with the real 7B extractor (`alos-extract` is written, never run against Qwen2.5-Coder). Time cost unknown.
- Full image build with the new pieces (`build.sh` end to end), including `llama-embedding` in `build-llama.sh` (built by me with the same flags on this box, but not through the script) and the CI workflow.
- The synthetic benchmark (Alice-MemBench-mini) with baselines and ablations: `almem` has the switches (`ALMEM_MODE`, `ALMEM_ABLATE`) but the benchmark was not written. So there is NO measured evidence yet that spreading activation beats plain cosine retrieval. Do not claim it.
- Policy generations, eval gate and Lua-scripted policy (design section 12, planned v0.7.1). Lua is only shipped in the image.
- Image memory, camera, bigger-machine port: design only (sections 17, 18).
