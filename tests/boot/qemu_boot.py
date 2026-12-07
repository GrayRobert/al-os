#!/usr/bin/env python3
"""Boot-test harness for AL-OS (PROTOTYPE: the expect engine is tested; the QEMU command lines are NOT yet run anywhere).
Boots the QEMU test build (sh mktemplate.sh serial) with serial console on stdio, then plays a scenario:
a list of ("expect", regex, seconds) and ("send", text) steps. Fails with the last 40 console lines when an expect times out.
  qemu_boot.py --image usb-template-serial.img --firmware bios|uefi --boot usb|sata|nvme --nic e1000|virtio-net-pci|rtl8139 SCENARIO
Scenarios are in SCENARIOS below. A fake command can be given instead of QEMU with --cmd (used to test the engine itself)."""
import sys, os, re, time, select, subprocess, argparse, tempfile, shutil

def qemu_cmd(a, data_img):
    q = ['qemu-system-x86_64', '-m', a.mem, '-smp', '2', '-nographic', '-no-reboot', '-serial', 'mon:stdio']
    if os.path.exists('/dev/kvm') and not a.no_kvm: q += ['-enable-kvm', '-cpu', 'host']
    if a.firmware == 'uefi': q += ['-drive', 'if=pflash,format=raw,readonly=on,file=' + a.ovmf]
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
    def __init__(self, cmd):
        self.p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0)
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
        try: self.p.kill()
        except Exception: pass

GREETING = r'Hi, I am a large language operating system AL-OS'
SCENARIOS = {
    # boot reaches greeting; data partition mounted; memory on
    'greeting': [('expect', r'memory partition ALOSDATA mounted', 300), ('expect', GREETING, 300)],
    'no-data-disk': [('expect', r'no ALOSDATA partition; running without memory', 300), ('expect', GREETING, 300)],
    # vault round trip is covered inside the guest by the init's own functions once a net stub exists (see DESIGN-HARDWARE.md 6.4)
}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--image'); ap.add_argument('--firmware', default='bios'); ap.add_argument('--boot', default='usb')
    ap.add_argument('--nic', default='e1000'); ap.add_argument('--mem', default='3072'); ap.add_argument('--ovmf', default='/usr/share/OVMF/OVMF_CODE.fd')
    ap.add_argument('--no-kvm', action='store_true'); ap.add_argument('--cmd'); ap.add_argument('scenario')
    a = ap.parse_args()
    tmp = tempfile.mkdtemp()
    try:
        if a.cmd: cmd = ['sh', '-c', a.cmd]
        else:
            a.image_copy = os.path.join(tmp, 'boot.img'); shutil.copy(a.image, a.image_copy)
            data = os.path.join(tmp, 'data.img'); subprocess.run(['truncate', '-s', '64M', data], check=True)
            if a.scenario != 'no-data-disk':
                subprocess.run(['mkfs.vfat', '-F', '32', '-n', 'ALOSDATA', data], check=True)
            cmd = qemu_cmd(a, data)
        s = Session(cmd)
        for step in SCENARIOS[a.scenario]:
            if step[0] == 'expect': s.expect(step[1], step[2]); print('ok: ' + step[1][:60])
            else: s.send(step[1])
        s.close(); print('PASS ' + a.scenario)
    except AssertionError as e:
        print('FAIL ' + a.scenario + '\n' + str(e)); sys.exit(1)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
main()
