# Gate and acceptance tests (host, no QEMU)

- `gate_policy.sh`: exercises the Gate policy (hosts, https only, raw IPs, query strings, taint length cap, kill switch).
  Needs network and a host `lua`; paths inside the script are the author's dev paths (/tmp/...), edit before use.
- `stub_llama_acceptance.sh`: scripted stand-in model. Plays the hardware acceptance flow
  (fork, build, test, promote, use, answer) so the warden/skills pipeline is proven without a real model.
  Run init with `LLAMA=` this script. It proves the pipeline only, not that a real model will choose these steps.
