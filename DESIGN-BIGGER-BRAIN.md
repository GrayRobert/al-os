# Bigger brain: could AL-OS run a model larger than 7B on a Chromebox? (research note, parked)

Status: research only, nothing built. Parked by Rob on 7 December 2026 to try later. Written 7 December 2026.
Labels: VERIFIED = read in the colibri README (https://github.com/JustVugg/colibri, homepage https://justvugg.github.io/colibri). GUESS = my arithmetic or background knowledge, not measured here.

## What colibri is (VERIFIED)
- Pure C inference engine for mixture-of-experts (MoE) models. Only a few experts fire per token, so the always-needed part stays in RAM, hot experts go on a GPU if present, and the rest are read from disk through a cache. Apache 2.0, about 55k stars, started July 2026.
- Needs 8 GB RAM minimum (16 GB better), 22 GB free disk for the smallest model, GPU optional, internet only for setup and download. Runs on CPU, Vulkan, CUDA, Metal. Also reads ordinary GGUF files. Models include GLM-5.2/5.3 (744B), DeepSeek V4, Kimi K3, MiMo, Qwen3.6/3.8/4, Qwen3-Coder, OLMoE, Flint, Inkling, Mistral-Large-4.

## Measured speeds from the README (on machines faster than a Chromebox)
| Model | Download | Speed (README) |
|---|---|---|
| GLM-5.2 744B | 429 GB | 0.05-0.1 tok/s cold on a 25 GB laptop; 1.83 on a 128 GB Ryzen AI Max+ 395 |
| DeepSeek V4 Flash 284B | 167 GB | 0.93 tok/s with 32 GB, CPU only |
| Qwen3-Coder-30B-A3B Q3_K_XL | 13.8 GB, wants about 15 GB RAM | 29-30 tok/s CPU on a Ryzen 7 8700GE with DDR5 |
| Qwen3.6-35B-A3B | 23 GB | 6.0 tok/s CPU on the same machine |
| OLMoE 7B | 14 GB (7 GB converted) | 22-23 tok/s CPU |

## Rob's Chromebox (from memory, /memory/entities/people/robert.md; not confirmed by a label photo)
i7, 16 GB RAM. Storage type unknown. A USB flash stick is what he uses today and it overheats.

## Storage: time per token if every needed expert comes off the drive (GUESS, arithmetic on assumed speeds)
Assumed read speeds are typical ranges, not measured on his hardware. GLM-5.2 reads about 11 GB of experts per token (VERIFIED); a 30B-A3B at about 3 bits reads about 1.3 GB per token worst case (GUESS).
| Drive | MB/s assumed | GLM-5.2 per token | 30B-A3B per token | Load 14 GB |
|---|---|---|---|---|
| Cheap USB flash | 40 | 275 s | 32 s | 6 min |
| Good USB 3 flash | 150 | 73 s | 9 s | 1.5 min |
| USB 3 SATA SSD | 400 | 28 s | 3 s | 35 s |
| Internal SATA M.2 (if so) | 450 | 24 s | 3 s | 31 s |
| USB 3.2 NVMe | 900 | 12 s | 1.4 s | 16 s |
Reading: the giant models are unusable on any of these. The useful target is a mid-size MoE (about 30B total, 3B active) that fits in RAM; then the drive mostly affects loading and page faults, and an SSD beats flash a lot. AL-OS's current copy-the-model-into-RAM trick stops working when the model is nearly as big as RAM.

## Fit with Alice's design
- Offline: yes at run time. Setup scripts need Python and internet, so they would run in CI and the static binary and model files would be baked into the image.
- GUESS: our pinned llama.cpp (b13001) may already load MoE GGUFs such as Qwen3-Coder-30B-A3B, so the cheapest experiment needs no new engine. Colibri's expert cache and streaming only pay off for models far larger than RAM, where speed collapses anyway.
- Unknowns: whether b13001 loads those models; whether a coder-tuned model follows the DO-tool format as well as Qwen2.5-Coder-7B; stick overheating under heavy random reads.

## Proposed v0.10 "bigger brain" option (not started)
1. On a host, test that our llama.cpp loads Qwen3-Coder-30B-A3B at Q3, measure working set, run the Alice tool prompt.
2. Add a second model file chosen at the boot menu; the 7B stays the default.
3. Add a disk read-speed line to !hwreport and !selftest so storage is known, not guessed.
4. Ask Rob what he can boot from: a USB 3 SSD or the Chromebox's internal drive.
