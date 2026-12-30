import os
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = ROOT / '.github' / 'scripts'
SOURCE = 'a' * 40


def find_bash():
    if sys.platform == 'win32':
        git_bash = Path(os.environ.get('ProgramFiles', r'C:\Program Files')) / 'Git' / 'bin' / 'bash.exe'
        return str(git_bash) if git_bash.is_file() else None
    return shutil.which('bash')


class DesktopVerificationArgumentsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.bash = find_bash()
        if not cls.bash:
            raise RuntimeError('bash is required to exercise the desktop verifiers')

    def verify(self, script, *args):
        result = subprocess.run(
            [self.bash, str(SCRIPTS / script), *args],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def test_preview_linux_keeps_existing_five_argument_contract(self):
        output = self.verify(
            'verify-platform-linux.sh', '.', 'amd64', '0.2.1-pre.6.2026123005', SOURCE, 'deb',
        )
        self.assertIn('missing package AEROVE-Concord-0.2.1-pre.6.2026123005-linux-amd64.deb', output)

    def test_stable_linux_uses_tag_version_not_build_in_filename(self):
        output = self.verify(
            'verify-platform-linux.sh', '.', 'arm64', '0.2.1', SOURCE, 'rpm', 'stable', '2026123007',
        )
        self.assertIn('missing package AEROVE-Concord-0.2.1-linux-arm64.rpm', output)

    def test_linux_rejects_wrong_channel_version_or_build(self):
        cases = [
            (('0.2.1', 'pre'), 'expected a prerelease'),
            (('0.2.1-pre.6.2026123005', 'stable', '2026123007'), 'expected a stable'),
            (('0.2.1', 'stable'), 'stable needs a numeric build number'),
            (('0.2.1', 'stable', 'oops'), 'stable needs a numeric build number'),
            (('0.2.1-pre.6.2026123005', 'pre', '2026123007'), 'build number does not match'),
            (('0.2.1', 'other'), 'unsupported release channel'),
        ]
        for tail, expected in cases:
            with self.subTest(arguments=tail):
                version, *channel = tail
                output = self.verify('verify-platform-linux.sh', '.', 'amd64', version, SOURCE, 'deb', *channel)
                self.assertIn(expected, output)

    def test_macos_rejects_cross_channel_bundle_ids_before_platform_checks(self):
        common = ('--arch', 'arm64', '--version', '0.2.1', '--build-number', '2026123007')
        self.assertIn(
            'expected the preview bundle identifier',
            self.verify('verify-platform-macos.sh', *common, '--bundle-id', 'dev.aerove.concord'),
        )
        self.assertIn(
            'expected the stable bundle identifier',
            self.verify('verify-platform-macos.sh', *common, '--bundle-id', 'dev.aerove.concord.preview', '--channel', 'stable'),
        )
        self.assertIn(
            'expected --channel pre or stable',
            self.verify('verify-platform-macos.sh', *common, '--bundle-id', 'dev.aerove.concord', '--channel', 'other'),
        )


class LinuxDebPayloadTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.bash = find_bash()
        if not cls.bash:
            raise RuntimeError('bash is required to exercise the desktop verifiers')

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.dist = self.root / 'dist'
        self.dist.mkdir()
        self.payload = self.root / 'payload'
        self.control = self.root / 'control'
        self.control.mkdir()
        self.command('dpkg-deb', '''
case "$1" in
  --field) case "$3" in Package) echo "$MOCK_NAME";; Architecture) echo amd64;; Version) echo "$MOCK_NATIVE";; esac ;;
  --extract) cp -R "$MOCK_PAYLOAD/." "$3"; chmod -R u=rwX,go=rX "$3"; chmod +x "$3/opt/$MOCK_NAME/$MOCK_NAME" "$3/opt/$MOCK_NAME/FlClashCore" "$3/opt/$MOCK_NAME/AEROVEConcordHelperService" ;;
  --control) mkdir -p "$3"; cp -R "$MOCK_CONTROL/." "$3" ;;
  *) exit 9 ;;
esac
''')
        self.command('readelf', 'printf "Class: ELF64\\nMachine: Advanced Micro Devices X86-64\\n"\n')
        self.command('jq', 'exec python "$MOCK_JQ" "$@"\n')
        (self.root / 'mock_jq.py').write_text('''
import json,sys
args=sys.argv[1:]
if args[0]=='-ce':
    values={args[i+1]:args[i+2] for i in range(len(args)-2) if args[i]=='--arg'}
    doc=json.load(open(args[-1],encoding='utf-8'))
    rows=[x for x in doc['artifacts'] if x['name']==values['name']]
    if doc['checksums']!=values['sums'] or len(rows)!=1: sys.exit(1)
    row=rows[0]
    if any(row.get(k)!=values[k] for k in ('arch','version','channel')) or row.get('os')!='linux' or row.get('commit')!=values['source'] or row.get('form') is not None: sys.exit(1)
    print(json.dumps(row))
else:
    doc=json.load(open(args[-1],encoding='utf-8')) if len(args)>2 else json.load(sys.stdin)
    if 'coreSha256' in args[1]: print(doc['coreSha256'])
    elif 'sha256' in args[1]: print(doc['sha256'])
    elif 'size' in args[1]: print(doc['size'])
    else: sys.exit(1)
''', encoding='utf-8')

    def command(self, name, body):
        path = self.bin / name
        path.write_text('#!/usr/bin/env bash\nset -e\n' + body, encoding='utf-8')
        path.chmod(0o755)

    def fixture(self, channel):
        preview = channel == 'pre'
        self.name = 'aerove-concord-preview' if preview else 'aerove-concord'
        self.app_id = 'dev.aerove.concord.preview' if preview else 'dev.aerove.concord'
        self.version = '0.2.1-pre.6.2026123005' if preview else '0.2.1'
        self.build = '2026123005' if preview else '2026123007'
        native = '0.2.1~pre.6+2026123005' if preview else '0.2.1+2026123007'
        mime = 'x-scheme-handler/aerove-concord-preview;' if preview else 'x-scheme-handler/clash;x-scheme-handler/clashmeta;x-scheme-handler/flclash;'
        unit = self.name + '-helper.service'
        bundle = self.payload / 'opt' / self.name
        (bundle / 'lib').mkdir(parents=True)
        (bundle / 'data' / 'flutter_assets').mkdir(parents=True)
        (bundle / 'data' / 'icudtl.dat').write_bytes(b'icu')
        core = bundle / 'FlClashCore'
        core.write_bytes(b'#!/bin/sh\n# fake core\n')
        digest = hashlib.sha256(core.read_bytes()).hexdigest()
        (bundle / 'manifest.json').write_text(json.dumps({'coreSha256': digest}), encoding='utf-8')
        (bundle / self.name).write_text('#!/bin/sh\n# ' + self.app_id, encoding='utf-8')
        (bundle / 'AEROVEConcordHelperService').write_text(
            f'#!/bin/sh\n# {digest}\n# /etc/systemd/system/{unit}\n# /run/{self.name}/helper.sock\n', encoding='utf-8',
        )
        for rel in ['libconcord_tsnet.so', 'lib/libflutter_linux_gtk.so', 'lib/libapp.so']:
            (bundle / rel).write_bytes(b'fake elf')
        for rel in [self.name, 'FlClashCore', 'AEROVEConcordHelperService']:
            (bundle / rel).chmod(0o755)
        desktop = self.payload / 'usr' / 'share' / 'applications' / (self.app_id + '.desktop')
        desktop.parent.mkdir(parents=True)
        desktop.write_text(f'StartupWMClass={self.app_id}\nExec={self.name} %U\nMimeType={mime}\n', encoding='utf-8')
        (self.control / 'postinst').write_text(f'#!/bin/sh\nln -sfn /opt/{self.name}/{self.name} /usr/bin/{self.name}\n', encoding='utf-8')
        (self.control / 'postrm').write_text(f'#!/bin/sh\ncase "$1" in remove|purge) : ;; esac\nrm -f /etc/systemd/system/{unit}\n', encoding='utf-8')
        asset = f'AEROVE-Concord-{self.version}-linux-amd64.deb'
        content = b'controlled fake deb'
        (self.dist / asset).write_bytes(content)
        sha = hashlib.sha256(content).hexdigest()
        sums = f'AEROVE-Concord-{self.version}-SHA256SUMS'
        (self.dist / sums).write_text(f'{sha}  {asset}\n', encoding='utf-8')
        (self.dist / 'manifest.json').write_text(json.dumps({'checksums': sums, 'artifacts': [{
            'name': asset, 'arch': 'amd64', 'version': self.version, 'channel': channel,
            'os': 'linux', 'commit': SOURCE, 'form': None, 'sha256': sha, 'size': len(content),
        }]}), encoding='utf-8')
        self.env = os.environ | {
            'PATH': str(self.bin) + os.pathsep + os.environ['PATH'],
            'MOCK_PAYLOAD': str(self.payload), 'MOCK_CONTROL': str(self.control),
            'MOCK_NAME': self.name, 'MOCK_NATIVE': native, 'MOCK_JQ': str(self.root / 'mock_jq.py'),
        }
        self.args = [str(self.dist), 'amd64', self.version, SOURCE, 'deb', channel, self.build]
        return bundle, desktop

    def run_verifier(self):
        return subprocess.run([self.bash, str(SCRIPTS / 'verify-platform-linux.sh'), *self.args],
                              cwd=ROOT, env=self.env, capture_output=True, text=True, check=False)

    def test_stable_and_preview_payload_identity_and_foreign_unit_rejected(self):
        for channel in ('pre', 'stable'):
            with self.subTest(channel=channel):
                # Each channel gets a fresh payload; both must pass all shared checks.
                if self.payload.exists(): shutil.rmtree(self.payload)
                for entry in self.dist.iterdir(): entry.unlink()
                bundle, desktop = self.fixture(channel)
                result = self.run_verifier()
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                original_desktop = desktop.read_text(encoding='utf-8')
                desktop.write_text(original_desktop.replace('MimeType=', 'MimeType=wrong-'), encoding='utf-8')
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('desktop entry has incorrect', result.stderr)
                desktop.write_text(original_desktop, encoding='utf-8')

                original_native = self.env['MOCK_NATIVE']
                self.env['MOCK_NATIVE'] = '0.2.1+999'
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('wrong Debian version', result.stderr)
                self.env['MOCK_NATIVE'] = original_native

                core = bundle / 'FlClashCore'
                original_core = core.read_bytes()
                core.write_bytes(b'#!/bin/sh\n# changed core\n')
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('packaged core does not match', result.stderr)
                core.write_bytes(original_core)

                artifact = self.dist / f'AEROVE-Concord-{self.version}-linux-amd64.deb'
                original_artifact = artifact.read_bytes()
                artifact.write_bytes(b'x' * len(original_artifact))
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('package SHA-256 differs', result.stderr)
                artifact.write_bytes(original_artifact)

                if channel == 'stable':
                    runner = bundle / self.name
                    original_runner = runner.read_text(encoding='utf-8')
                    runner.write_text('#!/bin/sh\n# dev.aerove.concord.preview', encoding='utf-8')
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn('preview application ID', result.stderr)
                    runner.write_text(original_runner, encoding='utf-8')

                other = 'aerove-concord-helper.service' if channel == 'pre' else 'aerove-concord-preview-helper.service'
                with (self.control / 'postrm').open('a', encoding='utf-8') as f:
                    f.write(f'rm -f /etc/systemd/system/{other}\n')
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("other channel's helper", result.stderr)


if __name__ == '__main__':
    unittest.main()
