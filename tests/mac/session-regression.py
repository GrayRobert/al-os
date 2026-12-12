#!/usr/bin/env python3
"""Mac terminal reporting regression. The core is a stand-in; OS hooks are real in CI."""
import errno
import os
import pty
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path


class Console:
    def __init__(self, launcher, *, argv=None, **env):
        self.fd, slave = pty.openpty()
        try:
            self.proc = subprocess.Popen(
                argv or ['sh', str(launcher)], stdin=slave, stdout=slave, stderr=slave,
                env={**os.environ, 'AL_TEST_RAMGB': '16', 'AL_NOWARM': '1',
                     'AL_IDLE_QUICK': '2', 'AL_IDLE_DEEP': '30', **env}, start_new_session=True,
            )
        finally:
            os.close(slave)
        self.buffer = b''

    def diagnostics(self):
        # These are synthetic fixtures, not a user's prompt or memory. Read before cleanup.
        extra = []
        for scratch in Path('/tmp').glob('alice.??????'):
            try:
                if (scratch / 'pid').read_text().strip() != str(self.proc.pid):
                    continue
                for name in ('out.txt', 'err.txt', 'autosleep.txt'):
                    f = scratch / 'tmp' / name
                    if f.is_file():
                        extra.append(f'{name}: {f.read_bytes()[-1200:]!r}')
                break
            except OSError:
                continue
        try:
            tree = subprocess.check_output(['ps', '-axo', 'pid=,ppid=,pgid=,stat=,comm='],
                                           text=True, timeout=3)
            rows = [line.split(maxsplit=4) for line in tree.splitlines()]
            family = {str(self.proc.pid)}
            for _ in rows:
                extended = family | {r[0] for r in rows if len(r) == 5 and r[1] in family}
                if extended == family:
                    break
                family = extended
            extra.extend('process: ' + ' '.join(r) for r in rows if r and r[0] in family)
        except (OSError, subprocess.SubprocessError):
            pass
        return '\n'.join(extra)

    def finish(self, expected, seconds=10):
        # Reap with poll()/waitpid(WNOHANG) and drain the native PTY. A banner
        # alone proves neither process exit nor that all PTY writers closed.
        end = time.monotonic() + seconds
        eof = False
        while time.monotonic() < end:
            status = self.proc.poll()
            if status is not None and eof:
                if status != expected:
                    raise AssertionError(f'expected exit {expected}, got {status}: {self.buffer[-4000:]!r}')
                # The process ended after its EXIT trap, so its scratch PID marker must be gone.
                for scratch in Path('/tmp').glob('alice.??????'):
                    try:
                        owner = (scratch / 'pid').read_text().strip()
                    except OSError:
                        continue
                    if owner == str(self.proc.pid):
                        raise AssertionError(f'launcher left scratch after exit: {scratch}')
                return
            if eof:
                time.sleep(0.05)
                continue
            if select.select([self.fd], [], [], 0.05)[0]:
                try:
                    chunk = os.read(self.fd, 65536)
                except OSError as e:
                    if e.errno != errno.EIO:
                        raise
                    chunk = b''  # some PTYs report end-of-stream as EIO
                if chunk:
                    self.buffer = (self.buffer + chunk)[-4000:]
                else:
                    eof = True
        raise AssertionError(f'expected exit {expected} and PTY EOF; '
                             f'poll={self.proc.poll()}, eof={eof}: {self.buffer[-4000:]!r}\n'
                             f'{self.diagnostics()}')

    def send(self, text):
        os.write(self.fd, text.encode())

    def expect(self, pattern, seconds=20):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            found = re.search(pattern, self.buffer)
            if found:
                self.last_match = found
                self.buffer = self.buffer[found.end():]
                return
            if not select.select([self.fd], [], [], 0.2)[0]:
                continue
            try:
                chunk = os.read(self.fd, 65536)
            except OSError as e:
                if e.errno != errno.EIO:
                    raise
                break
            if not chunk:
                break
            self.buffer += chunk
        raise AssertionError(f'missing {pattern!r}, status {self.proc.poll()}: {self.buffer[-4000:]!r}\n{self.diagnostics()}')

    def __enter__(self):
        return self

    def __exit__(self, exc_type, *_):
        try:
            if exc_type is not None or self.proc.poll() is None:
                try:
                    os.killpg(self.proc.pid, signal.SIGKILL)
                except (ProcessLookupError, PermissionError):
                    if self.proc.poll() is None:
                        self.proc.kill()
                end = time.monotonic() + 5
                while self.proc.poll() is None and time.monotonic() < end:
                    time.sleep(0.05)
                if self.proc.poll() is None:
                    raise RuntimeError(f'could not reap PTY fixture after SIGKILL\n{self.diagnostics()}')
        except (OSError, RuntimeError) as cleanup_error:
            if exc_type is None:
                raise
            print(f'secondary PTY cleanup failure: {cleanup_error}', file=sys.stderr, flush=True)
        finally:
            os.close(self.fd)


def refresh(pack):
    mac = pack / 'mac'
    paths = [mac / '../alice', mac / '../Alice.command']
    for name in ('bin', 'shim', 'init', 'alos-embed', 'alos-extract', 'embed.gguf', 'sandbox.sb.in', 'cores', 'version'):
        f = mac / name
        paths.extend(sorted(p for p in f.rglob('*') if p.is_file()) if f.is_dir() else [f])
    with (mac / 'SHA256SUMS').open('wb') as out:
        subprocess.run(['shasum', '-a', '256', *[str(f.relative_to(mac)) for f in paths]],
                       cwd=mac, stdout=out, check=True)


# Measure the system shell's status on a live PTY, not a pipe already at EOF.
# A newer Bash may distinguish the two itself; Apple Bash 3.2 does not.
probe = 'printf "probe ready\\n"; read -t 1 -r line; printf "idle=%s\\n" "$?"; read -r line; printf "eof=%s\\n" "$?"'
with Console(None, argv=['/bin/bash', '-c', probe]) as c:
    c.expect(rb'probe ready')
    c.expect(rb'idle=(1|14[0-9])\r?\n')
    print('system Bash PTY read -t:', c.last_match[1].decode(), flush=True)
    c.send('\x04')
    c.expect(rb'eof=1\r?\n')
    c.finish(0, seconds=5)


with tempfile.TemporaryDirectory(prefix='alos-session-') as tmp:
    pack = Path(tmp) / 'ALOSDATA'
    shutil.copytree(sys.argv[1], pack, ignore=shutil.ignore_patterns('al', 'mem', 'vault'))
    (pack / 'mac/model/brain-00001-of-00002.gguf').touch()
    state = pack / 'al'
    linux = state / 'gens/1/skills/chromehw.sh'
    linux.parent.mkdir(parents=True)
    linux.write_text('cat /proc/cpuinfo\n')
    for name, value in {'current': '1', 'nextgen': '2', 'stack': '1', 'ledger': ''}.items():
        (state / name).write_text(value + '\n')
    # The CI smoke test and acceptance flow already exercise the real embedder. Here we
    # need a deterministic PTY/input-loop test, while still using real almem and SQLite.
    embedder = pack / 'mac/bin/llama-embedding'
    embedder.write_text("""#!/bin/sh
while [ "$#" -gt 0 ]; do [ "$1" != -f ] || input=$2; shift; done
exec /usr/bin/perl -0777 -ne '
    my $vec = "[1" . ",0" x 383 . "]";
    my @inputs = split /<#sep#>/;
    print "[", join(",", map { $vec } @inputs), "]\\n";
' "$input"
""")
    embedder.chmod(0o755)
    stub = pack / 'mac/bin/llama-completion'
    stub.write_text(r'''#!/bin/sh
while [ "$#" -gt 0 ]; do [ "$1" != -f ] || prompt=$2; shift; done
turn=$(awk '/^<\|im_start\|>user$/ { if (getline > 0 && $0 !~ /^TOOL RESULT:/) { sub(/<\|im_end\|>$/, ""); turn=$0 } } END { print turn }' "$prompt")
case "$turn" in
'Please tell me about your underlying hardware')
  grep -q '^DO hwreport$' "$prompt" && grep -q 'chromehw (saved for Linux, unavailable here)' "$prompt" || exit 1
  echo 'DO hwreport' ;;
'Please learn a failing skill')
  latest=$(grep '^TOOL RESULT:' "$prompt" | tail -n 1)
  if grep -Eq 'FAIL.*(broken|works)' "$prompt" && printf '%s' "$latest" | grep -q 'notice from your own conscience'; then echo 'I now have a new skill. DO use broken | x'
  elif printf '%s' "$latest" | grep -q '^TOOL RESULT: FAIL'; then echo 'I now have a new skill. DO use broken | x'
  elif printf '%s' "$latest" | grep -q 'wrote skill broken'; then echo 'DO test broken | x => works'
  elif printf '%s' "$latest" | grep -q 'forked generation 1 into generation 2'; then echo 'DO build broken | echo works; exit 7'
  else echo 'DO fork'; fi ;;
*) echo 'Standing by.' ;;
esac
''')
    stub.chmod(0o755)
    refresh(pack)
    launcher = pack / 'alice'
    with Console(launcher) as c:
        c.expect(rb'What would you like me to do\?(\r?\n)+> ')
        c.send('Please tell me about your underlying hardware\n')
        c.expect(rb'Here is what I can see of my hardware')
        c.expect(rb'cpu\s+: [^\r\n]+\r?\n')
        c.expect(rb'memory:\s+\d+ MB')
        c.expect(rb'> ')
        c.send('Please learn a failing skill\n')
        c.expect(rb'Would you like me to\s+up-skill\?')
        c.send('yes\n')
        c.expect(rb'I did not learn a working skill for that\.')
        c.expect(rb'> ')
        time.sleep(4)  # cross the compressed quick-memory timeout with the terminal still connected
        assert c.proc.poll() is None, f'unexpected idle exit: {c.proc.returncode}'
        c.send('!log\n')
        c.expect(rb'I tested .broken. and it failed')
        c.expect(rb'auto sleep quick exit 0:')
        c.send('!kill\n')
        c.expect(rb'I saved my skills to the stick\.')
        c.expect(rb'Alice stopped\.')
        c.finish(0)
    assert linux.read_text() == 'cat /proc/cpuinfo\n'
    assert not list(state.glob('gens/*/skills/broken.sh'))
    with Console(launcher) as c:
        c.expect(rb'What would you like me to do\?(\r?\n)+> ')
        c.send('\x04')  # real EOF during an active timed wait, not a closed master
        c.expect(rb'Terminal input ended \(read status 1\)\. I did not run a final save\.')
        c.expect(rb'Alice stopped \(exit 1\)')
        c.finish(1)
    (state / 'current').write_text('bad\n')
    with Console(launcher) as c:
        c.expect(rb'I will not overwrite them this session')
        c.expect(rb'What would you like me to do\?(\r?\n)+> ')
        c.send('!kill\n')
        c.expect(rb'I could not confirm that my skills were saved\.')
        c.expect(rb'Alice stopped \(exit 1\)')
        c.finish(1)
    assert (state / 'current').read_text() == 'bad\n' and linux.is_file()
    print('PASS Mac session: hardware, rejected skill, idle, final save, EOF, failed restore')
