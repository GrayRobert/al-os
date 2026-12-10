#!/usr/bin/env python3
"""Boot-test harness for AL-OS (the expect engine is tested with a fake console; the QEMU command lines run first in CI).
Boots the QEMU test build (sh mktemplate.sh serial) with serial console on stdio, then plays a scenario:
a list of ("expect", regex, seconds) and ("send", text) steps. Fails with the last 40 console lines when an expect times out.
  qemu_boot.py --image usb-template-serial.img --firmware bios|uefi --boot usb|sata|nvme --nic e1000|virtio-net-pci|rtl8139 SCENARIO
Scenarios are in SCENARIOS below. A fake command can be given instead of QEMU with --cmd (used to test the engine itself)."""
import sys, os, re, time, select, subprocess, argparse, tempfile, shutil, signal

def qemu_cmd(a, data_img):
    q = ['qemu-system-x86_64', '-m', a.mem, '-smp', '2', '-nographic', '-no-reboot', '-serial', 'mon:stdio']
    if os.path.exists('/dev/kvm') and not a.no_kvm: q += ['-enable-kvm', '-cpu', 'host']
    else: q += ['-cpu', 'max']   # TCG: llama.cpp and the embedder are built for AVX2
    if a.firmware == 'uefi':
        fw = a.ovmf if a.ovmf and os.path.exists(a.ovmf) else next((f for f in ('/usr/share/ovmf/OVMF.fd', '/usr/share/OVMF/OVMF_CODE_4M.fd', '/usr/share/OVMF/OVMF_CODE.fd') if os.path.exists(f)), None)
        if not fw: sys.exit('no OVMF firmware found (apt install ovmf)')
        q += ['-bios', fw]
    boot, data = a.image_copy, data_img
    if a.boot == 'usb':
        q += ['-device', 'qemu-xhci,id=x', '-drive', 'if=none,id=b,format=raw,file=' + boot, '-device', 'usb-storage,bus=x.0,drive=b,bootindex=1',
              '-drive', 'if=none,id=d,format=raw,file=' + data, '-device', 'usb-storage,bus=x.0,drive=d']
    elif a.boot == 'sata':
        q += ['-device', 'ahci,id=ahci', '-drive', 'if=none,id=b,format=raw,file=' + boot, '-device', 'ide-hd,bus=ahci.0,drive=b,bootindex=1',
              '-drive', 'if=none,id=d,format=raw,file=' + data, '-device', 'ide-hd,bus=ahci.1,drive=d']
    else:
        q += ['-drive', 'if=none,id=b,format=raw,file=' + boot, '-device', 'nvme,drive=b,serial=al1,bootindex=1',
              '-drive', 'if=none,id=d,format=raw,file=' + data, '-device', 'nvme,drive=d,serial=al2']
    q += ['-netdev', 'user,id=n0', '-device', a.nic + ',netdev=n0']
    return q

class Session:
    def __init__(self, cmd, own_group=False):
        self.own_group = own_group
        self.p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  bufsize=0, start_new_session=own_group)
        self.buf = ''; self.log = []
    def _pump(self, t):
        r, _, _ = select.select([self.p.stdout], [], [], t)
        if r:
            d = os.read(self.p.stdout.fileno(), 65536)
            if not d: return False
            s = d.decode('utf-8', 'replace'); self.buf += s; self.log.append(s)
        return True
    def expect(self, rx, secs):
        end = time.time() + secs; pat = re.compile(rx, re.S)
        while time.time() < end:
            m = pat.search(self.buf)
            if m:
                self.buf = self.buf[m.end():]; return m
            if not self._pump(0.2) and not pat.search(self.buf): break
        tail = ''.join(self.log).replace('\r', '').split('\n')[-40:]
        raise AssertionError('timeout after %ss waiting for /%s/\n--- last console lines ---\n%s' % (secs, rx, '\n'.join(tail)))
    def send(self, text):
        self.p.stdin.write(text.encode()); self.p.stdin.flush()
    def close(self):
        try:
            if self.own_group: os.killpg(self.p.pid, signal.SIGKILL)
            else: self.p.kill()
        except ProcessLookupError: pass
        self.p.wait(timeout=5)
        self.p.stdin.close(); self.p.stdout.close()

GREETING = r'Hi, I am a large language operating system AL-OS'
SCENARIOS = {
    # boot reaches greeting; data partition mounted; memory on
    'greeting': [('expect', r'memory partition ALOSDATA mounted', 300), ('expect', GREETING, 300)],
    'no-data-disk': [('expect', r'no ALOSDATA partition; running without memory', 300), ('expect', GREETING, 300)],
    # the acceptance flow with the scripted stand-in model: she works out how to check, builds a skill, tests, promotes, uses it, answers
    'acceptance': [('expect', GREETING, 300), ('send', 'Please tell me about your underlying hardware\n'),
                   ('expect', r'Would\s+you\s+like\s+me\s+to\s+up-skill', 120), ('send', 'yes\n'),
                   ('expect', r'acquiring\s+new\s+skill', 60), ('expect', r'I\s+now\s+have\s+a\s+new\s+skill\s+for\s+checking', 120),
                   ('send', '!log\n'), ('expect', r'I\s+wrote\s+a\s+skill\s+called\s+.hw.', 30), ('expect', r'I\s+tested\s+.hw.\s+and\s+it\s+passed', 30), ('expect', r'I\s+made\s+generation\s+1\s+live', 30),
                   ('send', '!skills\n'), ('expect', r'hw:\s+cat\s+/proc/cpuinfo', 30),
                   ('send', '!log\n'), ('expect', r'I\s+made\s+generation\s+1\s+live', 30),
                   ('send', '!hwreport\n'), ('expect', r'cpu\s+:\s+\S+', 30), ('expect', r'boot mode: (UEFI|BIOS)', 30),
                   ('send', '!selftest\n'), ('expect', r'PASS language core file', 30), ('expect', r'PASS memory disk is writable', 30), ('expect', r'PASS my safe workspace runs a skill', 30),
                   ('send', '!net off\n'), ('expect', r'I\s+switched\s+my\s+network\s+off', 30)],
    # terminal mode on a Mac (CI macOS runner, the scripted stand-in model): the same conversation, the Mac's own hardware report, the sandbox self-check
    'acceptance-mac': [('expect', r'terminal\s+mode', 120), ('expect', GREETING, 300), ('send', 'Please tell me about your underlying hardware\n'),
                   ('expect', r'Would\s+you\s+like\s+me\s+to\s+up-skill', 120), ('send', 'yes\n'),
                   ('expect', r'acquiring\s+new\s+skill', 60), ('expect', r'I\s+now\s+have\s+a\s+new\s+skill\s+for\s+checking', 120),
                   ('send', '!log\n'), ('expect', r'I\s+wrote\s+a\s+skill\s+called\s+.hw.', 30), ('expect', r'I\s+tested\s+.hw.\s+and\s+it\s+passed', 30), ('expect', r'I\s+made\s+generation\s+1\s+live', 30),
                   ('send', '!hwreport\n'), ('expect', r'cpu\s+:\s+\S+', 30), ('expect', r'memory:\s+\d+\s+MB', 30),
                   ('send', '!selftest\n'), ('expect', r'PASS language core file', 30), ('expect', r'PASS memory disk is writable', 30), ('expect', r'PASS the sandbox stops a skill reading your home folder', 30), ('expect', r'PASS my safe workspace runs a skill', 30),
                   ('send', '!net off\n'), ('expect', r'I\s+switched\s+my\s+network\s+off', 30)],
    # vault round trip is covered inside the guest by the init's own functions once a net stub exists (see DESIGN-HARDWARE.md 6.4)
}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--image'); ap.add_argument('--firmware', default='bios'); ap.add_argument('--boot', default='usb')
    ap.add_argument('--nic', default='e1000'); ap.add_argument('--mem', default='3072'); ap.add_argument('--ovmf', default='')
    ap.add_argument('--no-kvm', action='store_true'); ap.add_argument('--cmd'); ap.add_argument('scenario')
    a = ap.parse_args()
    tmp = tempfile.mkdtemp()
    s = None
    try:
        if a.cmd: cmd = ['sh', '-c', a.cmd]
        else:
            a.image_copy = os.path.join(tmp, 'boot.img'); shutil.copy(a.image, a.image_copy)
            # the published image keeps only its first 128 MB, but its partition table says 5 GiB. Linux and syslinux cope; UEFI firmware (EDK2) rejects a partition that runs past the end of the disk. Restore the full size (sparse) like a real stick has.
            subprocess.run(['truncate', '-s', str(1048576 + 10485760 * 512), a.image_copy], check=True)
            data = os.path.join(tmp, 'data.img'); subprocess.run(['truncate', '-s', '64M', data], check=True)
            if a.scenario != 'no-data-disk':
                subprocess.run(['mkfs.vfat', '-F', '32', '-n', 'ALOSDATA', data], check=True)
            cmd = qemu_cmd(a, data)
        s = Session(cmd, own_group=bool(a.cmd and a.scenario == "acceptance-mac"))
        for step in SCENARIOS[a.scenario]:
            if step[0] == 'expect': s.expect(step[1], step[2]); print('ok: ' + step[1][:60])
            else: s.send(step[1])
    except AssertionError as e:
        print('FAIL ' + a.scenario + '\n' + str(e)); sys.exit(1)
    finally:
        try:
            if s is not None: s.close()
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    print('PASS ' + a.scenario)
main()
