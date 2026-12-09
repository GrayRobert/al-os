# Gate and acceptance tests (host, no QEMU)

- `gate_policy.sh`: exercises the Gate policy (hosts, https only, raw IPs, query strings, taint length cap, kill switch).
  Needs network and a host `lua`; paths inside the script are the author's dev paths (/tmp/...), edit before use.
- `stub_llama_acceptance.sh`: scripted stand-in model. Plays the hardware acceptance flow
  (fork, build, test, promote, use, answer) so her conscience/skills pipeline is proven without a real model.
  Run init with `LLAMA=` this script. It proves the pipeline only, not that a real model will choose these steps.

## Restore permissions regression
`bash tests/gate/restore_perms.sh` boots init on a data disk that already holds root-only (0600/0700) saved state, as the FAT ALOSDATA mount produces, and checks the restored skills are readable by her safe workspace user. It fails on v0.9.2 and passes from v0.9.3.

## Backlog
- When a skill test fails with "Permission denied" or "can't open", tell Alice it looks like a sandbox fault and to tell the human instead of retrying.
