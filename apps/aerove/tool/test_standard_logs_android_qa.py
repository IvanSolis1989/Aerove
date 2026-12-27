import hashlib
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
from textwrap import dedent
import unittest
import zipfile


ROOT = Path(__file__).resolve().parents[3]
WORKFLOW = (ROOT / '.github/workflows/aerove-standard-logs-qa.yml').read_text(encoding='utf-8')


def step(name):
    return WORKFLOW.split(f'      - name: {name}\n', 1)[1].split('\n      - ', 1)[0]


def python_step(name):
    return dedent(step(name).split("<<'PY'", 1)[1].split('\n', 1)[1].rsplit('\n          PY', 1)[0])


class StandardLogsApkTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix='standard-logs-apk-')
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.env = {**os.environ, 'PYTHONPATH': str(ROOT), 'PYTHONDONTWRITEBYTECODE': '1',
                    'GITHUB_RUN_NUMBER': '42', 'GITHUB_SHA': 'a' * 40}

    def test_build_resolves_prerelease_version_from_the_committed_pubspec(self):
        pubspec = self.root / 'apps/aerove/pubspec.yaml'
        pubspec.parent.mkdir(parents=True)
        pubspec.write_text('version: 0.14.0-beta.2\n', encoding='utf-8')

        def git(*args):
            return subprocess.check_output(['git', *args], cwd=self.root, text=True)

        git('init', '-q')
        git('add', 'apps/aerove/pubspec.yaml')
        git('-c', 'user.name=CI Fixture', '-c', 'user.email=ci@example.invalid', '-c', 'commit.gpgsign=false',
            'commit', '-qm', 'Log QA pubspec fixture')
        self.env['GITHUB_SHA'] = git('rev-parse', 'HEAD').strip()
        pubspec.write_text('version: 9.9.9+777\n', encoding='utf-8')

        prepare = python_step('Resolve the isolated Standard QA APK version')
        result = subprocess.check_output([sys.executable, '-c', prepare], cwd=self.root, env=self.env)
        self.assertEqual(json.loads(result), dict(source=self.env['GITHUB_SHA'],
                                                  versionName='0.14.0-beta.2', versionCode=2026102242))
        build = step('Build the stock Standard x86_64 APK once')
        self.assertIn('apk-build-inputs.json', build)
        self.assertIn("jq -er '.versionName'", build)
        self.assertIn("jq -er '.versionCode'", build)
        self.assertIn('--build-name "$version_name" --build-number "$version_code"', build)

    def test_only_matching_package_source_signature_and_abi_create_an_apk_receipt(self):
        evidence = self.root / 'standard-logs-evidence'
        evidence.mkdir()
        apk = self.root / 'sample.apk'
        signer = 'b' * 64
        (self.root / 'standard-logs-signer.txt').write_text(signer, encoding='utf-8')
        planned = dict(source=self.env['GITHUB_SHA'], versionName='0.14.0-beta.2', versionCode=2026102242)
        badging = ("package: name='com.follow.clash.dev' versionCode='2026102242' versionName='0.14.0-beta.2'\n"
                   "sdkVersion:'24'\nnative-code: 'x86_64'\n")
        signature = 'Verified using v2 scheme (APK Signature Scheme v2): true\n'
        verify = python_step('Verify the APK and the packaged Go, Rust and Flutter libraries')

        for report, value, error in [
            ('badging', badging.replace('beta.2', 'beta.1'), 'differs from the build inputs'),
            ('badging', badging.replace('2026102242', '1'), 'differs from the build inputs'),
            ('badging', badging.replace('clash.dev', 'clash'), 'differs from the build inputs'),
            ('badging', badging.replace('x86_64', 'arm64-v8a'), 'differs from the APK native library'),
            ('signature', signature.replace('true', 'false'), 'lacks a verified v2 or v3 signature'),
            ('signer', 'c' * 64, 'Original APK signer mismatch'),
            ('source', 'd' * 40, 'belong to another source'),
            ('elf', 183, 'Native library is not a little-endian ELF for x86_64'),
            (None, None, None),
        ]:
            with self.subTest(report=report, value=value):
                elf = bytearray(64)
                elf[:7] = b'\x7fELF\x02\x01\x01'
                struct.pack_into('<HI', elf, 18, value if report == 'elf' else 62, 1)
                struct.pack_into('<H', elf, 52, 64)
                with zipfile.ZipFile(apk, 'w') as archive:
                    for name in ('app', 'clash', 'flutter', 'rust_api'):
                        archive.writestr(f'lib/x86_64/lib{name}.so', elf)
                (evidence / 'apk-build-inputs.json').write_text(
                    json.dumps({**planned, 'source': value if report == 'source' else planned['source']}),
                    encoding='utf-8',
                )
                (evidence / 'standard-logs-badging.txt').write_text(
                    value if report == 'badging' else badging, encoding='utf-8',
                )
                (evidence / 'standard-logs-signature.txt').write_text(
                    value if report == 'signature' else signature, encoding='utf-8',
                )
                (evidence / 'standard-logs-cert.txt').write_text(
                    'Signer #1 certificate SHA-256 digest: ' + (value if report == 'signer' else signer),
                    encoding='utf-8',
                )
                result = subprocess.run([sys.executable, '-c', verify, str(apk), str(self.root)], cwd=ROOT,
                                        env=self.env, text=True, capture_output=True)
                receipt = evidence / 'apk.json'
                if error:
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(error, result.stderr)
                    self.assertFalse(receipt.exists())
                else:
                    self.assertEqual(result.returncode, 0, result.stderr)
                    row = json.loads(receipt.read_text(encoding='utf-8'))
                    self.assertEqual(row['apkSha256'], hashlib.sha256(apk.read_bytes()).hexdigest())
                    self.assertEqual(row['version'], planned['versionName'])
                    self.assertEqual(row['versionCode'], planned['versionCode'])
                    self.assertEqual(row['signerSha256'], signer)
                    self.assertEqual(row['abi'], 'x86_64')
                    self.assertEqual(len(row['nativeLibraries']), 4)
                    self.assertFalse(row['releaseAccepted'])
