import os
import json
import shlex
import sys
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from tool import ci_verify


ROOT = Path(__file__).resolve().parents[3]
WORKFLOWS = ROOT / '.github/workflows'
FULL = (WORKFLOWS / 'xclash-android.yaml').read_text(encoding='utf-8')


def run_block(name):
    lines = FULL.splitlines()
    start = lines.index(f'      - name: {name}')
    start = next(index for index in range(start + 1, len(lines))
                 if lines[index] == '        run: |') + 1
    result = []
    for line in lines[start:]:
        if line and not line.startswith('          '):
            break
        result.append(line[10:])
    return '\n'.join(result)


class WorkflowPolicyTest(unittest.TestCase):
    def test_every_suite_covering_dns_tests_prepares_the_pinned_core_source(self):
        dependency = 'test/models/dns_override_test.dart'
        required = {
            name for name, suite in ci_verify.SUITES.items()
            if any(dependency == path or dependency.startswith(path.rstrip('/') + '/')
                   for path in suite['paths'])
        }
        self.assertEqual(required, {'luminous', 'regression-software'})
        for name in required:
            group = 'regressions' if ci_verify.SUITES[name]['rust'] else 'render'
            job = re.search(rf'(?ms)^  {group}:\n(.*?)(?=^  [a-z][a-z_-]*:|\Z)', FULL)[1]
            preparation = "      - name: Prepare official Core source for DNS contract tests\n" \
                f"        if: ${{{{ matrix.suite == '{name}' }}}}\n" \
                "        run: python3 tool/mihomo_source.py prepare"
            with self.subTest(suite=name):
                self.assertIn(preparation, job)
                self.assertLess(job.index(preparation),
                                job.index('Run preserved verification combination'))

    def test_generated_artifact_id_consumers_download_into_the_replay_directory(self):
        downloads = re.findall(
            r'artifact-ids: \$\{\{ needs.prep.outputs.generated_artifact_id \}\}\n'
            r'(.*?)(?=\n      - |\n  [a-z]|\Z)', FULL, re.DOTALL,
        )
        self.assertEqual(len(downloads), 4)
        for download in downloads:
            self.assertIn('merge-multiple: true', download)
            self.assertIn('path: ${{ runner.temp }}/xclash-generated', download)

    def test_composite_font_action_keeps_timeout_on_workflow_callers(self):
        font = (ROOT / '.github/actions/aerove-test-font/action.yaml').read_text(encoding='utf-8')
        self.assertNotIn('timeout-minutes:', font)
        callers = re.findall(
            r'- uses: \./\.github/actions/aerove-test-font\n(.*?)(?=\n      - |\n  [a-z]|\Z)',
            FULL, re.DOTALL,
        )
        self.assertEqual(len(callers), 4)
        for caller in callers:
            self.assertIn('timeout-minutes: 10', caller)

    def test_host_cache_miss_and_nonexact_match_stop_before_the_native_tests(self):
        git = Path(shutil.which('git')).resolve()
        bash = git.parent.parent / 'bin/bash.exe' if os.name == 'nt' else shutil.which('bash')
        script = run_block('Require exact producer host Rust cache')
        for hit in ['', 'false']:
            with self.subTest(cache_hit=hit):
                result = subprocess.run(
                    [str(bash), '-e', '-o', 'pipefail', '-c', script],
                    cwd=ROOT / 'apps/aerove', env={**os.environ, 'HOST_RUST_CACHE_HIT': hit},
                    capture_output=True, text=True,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('Rebuild the native producer', result.stdout)

    def test_parallel_consumers_share_one_preparation_and_an_explicit_success_gate(self):
        def job(name):
            match = re.search(rf'(?ms)^  {name}:\n(.*?)(?=^  [a-z][a-z_-]*:|\Z)', FULL)
            self.assertIsNotNone(match, name)
            return match[1]

        self.assertEqual(FULL.count('dart run build_runner build'), 1)
        self.assertIn('needs: reuse', job('prep'))
        self.assertIn("needs.reuse.outputs.run_id == ''", job('prep'))
        self.assertIn('needs: prep', job('apk'))
        self.assertNotIn('needs: verify', job('apk'))
        self.assertIn("always() && needs.prep.result != 'skipped'", job('verify'))
        self.assertIn('needs: [prep, static, render, native, regressions]', job('verify'))
        self.assertIn('CI_VERIFY_NEEDS: ${{ toJSON(needs) }}', job('verify'))
        self.assertIn('python3 tool/ci_verify.py gate', job('verify'))
        self.assertIn('needs: [promotion_request, reuse, verify, apk]', job('release'))
        release = job('release')
        selected = job('reuse')
        self.assertIn('python3 tool/aerove_artifact.py select-build', selected)
        self.assertIn('--build-run "$ACCEPTED_BUILD_RUN" --release-run "$GITHUB_RUN_ID"', selected)
        self.assertIn('python3 tool/aerove_artifact.py validate', release)
        self.assertIn('python3 tool/aerove_artifact.py promotion-receipt', release)
        publish = run_block('Publish verified APK to Releases')
        self.assertLess(publish.index('python3 tool/aerove_artifact.py check-promotion'),
                        publish.index('gh release create'))
        self.assertIn('needs.reuse.outputs.run_id || github.run_id', job('release'))
        self.assertIn('hooks_runner/shared/rust_api', job('native'))
        self.assertIn('hooks_runner/shared/rust_api', job('apk'))
        self.assertIn('tool/ci_verify.py host-assets --record', job('native'))
        native_consumers = job('regressions')
        self.assertIn('id: host_rust_cache', native_consumers)
        self.assertIn('fail-on-cache-miss: true', native_consumers)
        self.assertIn('steps.host_rust_cache.outputs.cache-hit', native_consumers)
        self.assertIn('tool/ci_verify.py host-assets', native_consumers)
        self.assertLess(native_consumers.index('Require exact producer host Rust cache'),
                        native_consumers.index('Run preserved verification combination'))
        self.assertIn('-aerove-rust-host-v2-', job('native'))
        self.assertIn('-aerove-rust-host-v2-', native_consumers)

    def test_release_gate_only_accepts_explicit_original_artifact_promotion(self):
        release = re.search(r'(?ms)^  release:\n(.*?)(?=^  [a-z][a-z_-]*:|\Z)', FULL)[1]
        condition = re.search(r'\$\{\{(.*?)\}\}', release, re.DOTALL)[1]
        approved = {
            'github.repository': 'IvanSolis1989/Aerove', 'github.ref': 'refs/heads/main',
            'github.event_name': 'workflow_dispatch', 'needs.promotion_request.result': 'success',
            'needs.reuse.result': 'success', 'needs.reuse.outputs.run_id': '123',
            'inputs.prepare_sources': False, 'inputs.verification_recheck': False,
            'inputs.publish_release': True, 'inputs.accepted_build_run': '123',
            'needs.verify.result': 'skipped', 'needs.apk.result': 'skipped',
        }

        def allows(changes=None, cancelled=False):
            context = {**approved, **(changes or {})}
            expression = condition.replace('cancelled()', repr(cancelled))
            expression = re.sub(r'\b(?:github|needs|inputs)\.[\w.]+',
                                lambda match: repr(context[match[0]]), expression)
            expression = re.sub(r'!(?!=)', ' not ', expression)
            expression = ' '.join(expression.replace('&&', ' and ').replace('||', ' or ').split())
            return bool(eval(expression, {'__builtins__': {}}, {}))

        self.assertTrue(allows())
        self.assertFalse(allows(cancelled=True))
        for key, value in (
            ('github.repository', 'fork/repository'), ('github.ref', 'refs/heads/feature'),
            ('github.event_name', 'push'), ('inputs.publish_release', False),
            ('inputs.accepted_build_run', ''), ('inputs.prepare_sources', True),
            ('inputs.verification_recheck', True), ('needs.reuse.outputs.run_id', ''),
            ('needs.promotion_request.result', 'failure'), ('needs.reuse.result', 'failure'),
            ('needs.promotion_request.result', 'skipped'), ('needs.reuse.result', 'skipped'),
        ):
            with self.subTest(field=key, value=value):
                self.assertFalse(allows({key: value}))

    def test_selected_original_must_have_successful_verify_and_apk_jobs(self):
        from tool.test_aerove_artifact import ExplicitBuildPromotionTest, SOURCE
        fixture = ExplicitBuildPromotionTest()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        selected = fixture.select()
        self.assertEqual(selected['run_id'], 123)
        self.assertEqual(selected['build_source'], SOURCE)
        self.assertEqual(selected['build_attempt'], 2)
        for name in ('verify', 'apk'):
            job = next(job for job in fixture.jobs if job['name'] == name)
            for conclusion in ('failure', 'skipped', 'cancelled'):
                job['conclusion'] = conclusion
                with self.subTest(job=name, conclusion=conclusion), self.assertRaises(fixture.module.ArtifactError):
                    fixture.select()
            job['conclusion'] = 'success'
            fixture.jobs.remove(job)
            with self.subTest(job=name, conclusion='missing'), self.assertRaises(fixture.module.ArtifactError):
                fixture.select()
            fixture.jobs.append(job)

    def test_matrix_consumers_restore_caches_and_keep_performance_on_its_own_runner(self):
        for name in ['render', 'regressions']:
            match = re.search(rf'(?ms)^  {name}:\n(.*?)(?=^  [a-z][a-z_-]*:|\Z)', FULL)
            contents = match[1]
            self.assertIn('runs-on: ubuntu-24.04', contents)
            self.assertIn('cache-read-only: true', contents)
            self.assertIn('fromJSON(needs.prep.outputs.', contents)
            self.assertIn('tool/ci_verify.py run', contents)
            self.assertNotIn('uses: actions/cache@', contents)
        action = (ROOT / '.github/actions/flutter/action.yaml').read_text(encoding='utf-8')
        self.assertIn("inputs.cache-read-only != 'true'", action)
        self.assertIn('uses: actions/cache/restore@', action)
        font = (ROOT / '.github/actions/aerove-test-font/action.yaml').read_text(encoding='utf-8')
        self.assertIn("inputs.save-cache == 'true'", font)
        self.assertIn('hashlib.sha256(path.read_bytes()).hexdigest() == expected', font)

    def test_all_active_actions_are_pinned_to_full_commits(self):
        paths = [*WORKFLOWS.glob('*.yaml'),
                 *(ROOT / '.github/actions').rglob('action.yaml'),
                 *(ROOT / '.github/actions').rglob('action.yml')]
        for path in paths:
            contents = path.read_text(encoding='utf-8')
            uses = re.findall(r'^\s+(?:- )?uses:\s+(\S+)', contents, re.MULTILINE)
            with self.subTest(path=path):
                if path.name in ('action.yaml', 'action.yml'):
                    self.assertTrue(uses or re.search(r'^\s+(?:- )?run:\s+\S', contents, re.MULTILINE))
                else:
                    self.assertTrue(uses)
                for action in uses:
                    if action.startswith('./'):
                        local = (ROOT / action[2:]).resolve()
                        self.assertTrue(local.is_relative_to(ROOT))
                        if action.startswith('./.github/workflows/'):
                            self.assertEqual(local.parent, WORKFLOWS.resolve())
                            self.assertIn(local.suffix, ('.yaml', '.yml'))
                            self.assertTrue(local.is_file())
                        else:
                            self.assertTrue(any((local / name).is_file()
                                                for name in ('action.yaml', 'action.yml')))
                        continue
                    self.assertRegex(action, r'^[\w.-]+/[\w./-]+@[0-9a-f]{40}$')

    def test_apk_uses_the_mirror_for_the_flutter_sdk_plugin_classpath(self):
        name = 'Register Maven Central before the Flutter SDK plugin portal'
        apk = re.search(r'(?ms)^  apk:\n(.*?)(?=^  [a-z][a-z_-]*:|\Z)', FULL)[1]
        self.assertLess(apk.index('uses: ./.github/actions/flutter'), apk.index(name))
        self.assertLess(apk.index(name), apk.index('uses: ./.github/actions/maven-central-mirror'))
        self.assertLess(apk.index('uses: ./.github/actions/maven-central-mirror'),
                        apk.index('Build Android arm64'))

        git = Path(shutil.which('git')).resolve()
        bash = git.parent.parent / 'bin/bash.exe' if os.name == 'nt' else shutil.which('bash')
        with tempfile.TemporaryDirectory(prefix='aerove-flutter-gradle-') as sdk:
            settings = Path(sdk) / 'packages/flutter_tools/gradle/settings.gradle.kts'
            settings.parent.mkdir(parents=True)
            original = 'dependencyResolutionManagement { repositories { google(); mavenCentral() } }\n'
            settings.write_text(original, encoding='utf-8')
            for _ in range(2):
                subprocess.run([str(bash), '-e', '-c', run_block(name)], check=True,
                               env={**os.environ, 'FLUTTER_ROOT': Path(sdk).as_posix()})
            self.assertEqual(settings.read_text(encoding='utf-8'),
                             'pluginManagement {\n    repositories {\n        mavenCentral()\n'
                             '        gradlePluginPortal()\n    }\n}\n' + original)

    def test_official_source_and_real_go_resolution_precede_generated_tree_export(self):
        generate = run_block('Generate and format sources')
        self.assertIn('(cd ../../packages/aerove_client && dart run intl_utils:generate)', generate)
        self.assertIn('(cd ../../packages/aerove_client && dart run build_runner build --delete-conflicting-outputs)', generate)
        self.assertIn('dart format ../../packages/aerove_client/lib lib test', generate)
        prepare = generate.index('python3 tool/mihomo_source.py prepare')
        tidy = generate.index('(cd core && go mod tidy)')
        capture = generate.index('git -C "$GITHUB_WORKSPACE" diff --cached')
        self.assertLess(prepare, tidy)
        self.assertLess(tidy, capture)
        core = run_block('Verify Core background telemetry')
        self.assertIn('go test . -run UiTelemetry -count=2', core)
        self.assertIn('\ngo test .', core)
        self.assertEqual(FULL.count('flutter build apk '), 1)


class GeneratedPatchGitTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix='aerove-workflow-')
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name) / 'repo'
        self.root.mkdir()
        self.product = self.root / 'apps/aerove'
        self.runner = Path(temporary.name) / 'runner'
        self.runner.mkdir()
        self.environment = {
            **os.environ, 'GIT_CONFIG_NOSYSTEM': '1', 'GIT_CONFIG_GLOBAL': os.devnull,
            'GIT_AUTHOR_NAME': 'Offline Test', 'GIT_COMMITTER_NAME': 'Offline Test',
            'GIT_AUTHOR_EMAIL': 'test@example.invalid',
            'GIT_COMMITTER_EMAIL': 'test@example.invalid',
            'GITHUB_WORKSPACE': self.root.as_posix(), 'RUNNER_TEMP': self.runner.as_posix(),
            'GIT_TERMINAL_PROMPT': '0',
        }
        self.git('init', '-q')
        self.git('config', 'core.autocrlf', 'false')
        self.generated = (
            'lib/example.g.dart', 'test/example_test.dart', 'core/main.go',
            'core/go.mod', 'core/go.sum', 'pubspec.lock',
        )
        self.shared_generated = ('lib/models/generated/example.g.dart', 'pubspec.lock')
        self.shared = self.root / 'packages/aerove_client'
        for relative in self.shared_generated:
            path = self.shared / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('before\n', encoding='utf-8', newline='\n')
        for relative in self.generated:
            path = self.product / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('before\n', encoding='utf-8', newline='\n')
        (self.root / 'shared-contract.txt').write_text('shared source\n', encoding='utf-8')
        self.git('add', '--all')
        self.git('-c', 'commit.gpgsign=false', 'commit', '-qm', 'workspace source')
        git = Path(shutil.which('git')).resolve()
        self.bash = git.parent.parent / 'bin/bash.exe' if os.name == 'nt' else shutil.which('bash')
        self.assertTrue(self.bash and Path(self.bash).is_file(), 'Bash is required for workflow replay')

    def git(self, *arguments):
        completed = subprocess.run(
            ['git', *arguments], cwd=self.root, env=self.environment,
            capture_output=True, text=True, encoding='utf-8',
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        return completed.stdout.strip()

    def shell(self, script, success=True):
        completed = subprocess.run(
            [str(self.bash), '-e', '-o', 'pipefail', '-c', script],
            cwd=self.product, env=self.environment, capture_output=True,
            text=True, encoding='utf-8',
        )
        if success:
            self.assertEqual(completed.returncode, 0, completed.stderr)
        else:
            self.assertNotEqual(completed.returncode, 0, completed.stdout)

    def capture(self):
        for relative in self.generated:
            (self.product / relative).write_text('after\n', encoding='utf-8', newline='\n')
        for relative in self.shared_generated:
            (self.shared / relative).write_text('after\n', encoding='utf-8', newline='\n')
        commands = '\n'.join(line for line in run_block('Generate and format sources').splitlines()
                             if line.startswith('git -C '))
        self.assertEqual(len(commands.splitlines()), 4)
        self.shell(commands)
        bundle = self.runner / 'xclash-generated'
        bundle.mkdir()
        for name in ('xclash-generated.patch', 'xclash-verified-tree.txt'):
            shutil.copyfile(self.runner / name, bundle / name)
        return bundle

    def test_generated_go_locks_and_code_replay_to_the_same_whole_repository_tree(self):
        bundle = self.capture()
        patch = (bundle / 'xclash-generated.patch').read_text(encoding='utf-8')
        for relative in self.generated:
            self.assertIn(f'diff --git a/apps/aerove/{relative} b/apps/aerove/{relative}', patch)
        for relative in self.shared_generated:
            self.assertIn(f'diff --git a/packages/aerove_client/{relative} b/packages/aerove_client/{relative}', patch)
        self.assertEqual(self.git('diff', '--cached', '--name-only'), '')
        verified = (bundle / 'xclash-verified-tree.txt').read_text(encoding='ascii').strip()
        self.assertNotEqual(verified, self.git('rev-parse', 'HEAD^{tree}'))
        self.assertEqual(self.git('ls-tree', '--name-only', verified), 'apps\npackages\nshared-contract.txt')
        self.git('restore', '--worktree', '--', 'apps/aerove', 'packages/aerove_client')
        self.shell(run_block('Apply verified generated sources'))
        self.assertEqual(self.git('diff', '--cached', '--name-only'), '')
        for relative in self.generated:
            self.assertEqual((self.product / relative).read_text(encoding='utf-8'), 'after\n')
        for relative in self.shared_generated:
            self.assertEqual((self.shared / relative).read_text(encoding='utf-8'), 'after\n')
        self.assertEqual((self.root / 'shared-contract.txt').read_text(encoding='utf-8'), 'shared source\n')

    def test_replay_rejects_a_different_shared_root_tree(self):
        self.capture()
        self.git('restore', '--worktree', '--', 'apps/aerove', 'packages/aerove_client')
        (self.root / 'shared-contract.txt').write_text('different source\n', encoding='utf-8')
        self.git('add', 'shared-contract.txt')
        self.shell(run_block('Apply verified generated sources'), success=False)

    def test_replay_rejects_an_omitted_go_lock_change(self):
        bundle = self.capture()
        self.git('restore', '--worktree', '--', 'apps/aerove', 'packages/aerove_client')
        patch = bundle / 'xclash-generated.patch'
        sections = re.split(r'(?=^diff --git )', patch.read_text(encoding='utf-8'), flags=re.MULTILINE)
        patch.write_text(''.join(section for section in sections
                                 if not section.startswith('diff --git a/apps/aerove/core/go.sum ')),
                         encoding='utf-8', newline='\n')
        self.shell(run_block('Apply verified generated sources'), success=False)

    def test_replay_rejects_an_omitted_shared_lock_change(self):
        bundle = self.capture()
        self.git('restore', '--worktree', '--', 'apps/aerove', 'packages/aerove_client')
        patch = bundle / 'xclash-generated.patch'
        sections = re.split(r'(?=^diff --git )', patch.read_text(encoding='utf-8'), flags=re.MULTILINE)
        patch.write_text(''.join(section for section in sections
                                 if not section.startswith('diff --git a/packages/aerove_client/pubspec.lock ')),
                         encoding='utf-8', newline='\n')
        self.shell(run_block('Apply verified generated sources'), success=False)



class OriginalApkRecheckWorkflowTest(unittest.TestCase):
    def job(self, name):
        return re.search(rf'(?ms)^  {name}:\n(.*?)(?=^  [a-z][a-z_-]*:|\Z)', FULL)[1]

    def test_std140_integrity_exception_preserves_sdk_matrix_commands_and_permissions(self):
        from tool import aerove_artifact as artifact
        baseline = FULL.replace(artifact.RECHECK_DESCRIPTION_140, artifact.RECHECK_DESCRIPTION_136).replace(
            artifact.RECHECK_MODE_140, 'Recheck test fixes only; ignored when building or publishing an APK')
        artifact._workflow_inputs_unchanged(baseline, FULL, build_run=artifact.RECHECK_RUN_140)
        for old, new in [("FLUTTER_VERSION: '3.47.6'", "FLUTTER_VERSION: 'changed'"),
                         ('fail-fast: false', 'fail-fast: true'), ('contents: read', 'contents: write'),
                         ('python3 tool/ci_verify.py gate', 'true')]:
            self.assertIn(old, FULL)
            with self.subTest(old=old), self.assertRaises(artifact.ArtifactError):
                artifact._workflow_inputs_unchanged(baseline, FULL.replace(old, new), build_run=artifact.RECHECK_RUN_140)

    def test_recheck_has_explicit_original_run_and_cannot_build_or_publish(self):
        self.assertIn('original_build_run:', FULL)
        self.assertIn('Recheck reviewed test fixes or fixed Std140 dependency integrity; never build or publish an APK', FULL)
        self.assertNotIn('inspect-original140', FULL)
        self.assertIn('reviewed Std55 40488925368 or Std74 40797508485 or Std124 41657833826 or Std130 41958446662 or Std133 41990578294 or Std136 42023232876 or Std140 42040809724 only', FULL)
        origin = run_block('Select the explicit original APK for a verification recheck')
        for guard in ('test "$GITHUB_EVENT_NAME" = workflow_dispatch', 'test "$BUILD_APK" = false',
                      'test "$PUBLISH_RELEASE" = false', 'test "$PREPARE_SOURCES" = false'):
            self.assertIn(guard, origin)
        self.assertIn('!inputs.verification_recheck', self.job('apk'))
        self.assertIn('!inputs.verification_recheck', self.job('release'))
        self.assertIn("inputs.verification_recheck || needs.reuse.outputs.run_id == ''", self.job('prep'))
        for group in ('render', 'regressions'):
            self.assertIn('fail-fast: false', self.job(group))
        self.assertIn("needs.verify.result == 'success'", self.job('recheck'))
        self.assertIn('needs: [reuse, verify]', self.job('recheck'))
        self.assertNotIn('flutter build', self.job('recheck'))
        self.assertIn('recheck-receipt', self.job('recheck'))

    def test_promotion_selects_and_revalidates_original_source_without_rewriting_build_info(self):
        self.assertIn('find-rechecked', self.job('reuse'))
        release = self.job('release')
        self.assertIn('BUILD_SOURCE: ${{ needs.reuse.outputs.build_source || github.sha }}', release)
        self.assertIn('--source "$BUILD_SOURCE" --tree', release)
        self.assertIn('--promotion-source "$GITHUB_SHA" --recheck-run "$RECHECK_RUN"', release)
        self.assertIn('test "$(jq -r .source dist/BUILD_INFO.json)" = "$BUILD_SOURCE"', release)
        self.assertIn('--target "$RELEASE_SOURCE"', release)
        self.assertNotIn('> dist/BUILD_INFO.json', release)
        notes = run_block('Publish verified APK to Releases')
        self.assertIn('--repo "$GITHUB_WORKSPACE" --build-run "$ACCEPTED_BUILD_RUN" --release-run "$GITHUB_RUN_ID"', notes)
        self.assertIn('--source "$BUILD_SOURCE" --changelog-source "$RELEASE_SOURCE"', notes)
        self.assertIn('--build-source "$RELEASE_SOURCE" --source "$main"', notes)
        self.assertIn('apksigner" verify --print-certs', release)

    def test_main_push_source_sync_graph_skips_all_app_jobs_and_publication(self):
        reuse = self.job('reuse')
        self.assertIn("if: ${{ github.event_name == 'push' && github.ref == 'refs/heads/main' }}", reuse)
        sync = run_block('Record source sync without selecting, building or publishing an application')
        self.assertIn("echo 'mode=source-sync'", sync)
        self.assertNotRegex(sync, r'python|flutter|dart|aerove_artifact|upload-artifact')
        self.assertIn("if: ${{ inputs.publish_release }}", reuse)
        self.assertIn('No accepted original artifact; publish never rebuilds.', reuse)
        self.assertIn('needs: reuse', self.job('prep'))
        self.assertIn('needs: promotion_request', reuse)
        self.assertIn('accepted_build_run:', FULL)
        self.assertNotIn('|| github.sha', reuse)
        skipped = []
        for name in ('prep', 'static', 'native', 'render', 'regressions', 'verify', 'apk', 'recheck'):
            self.assertIn("if: ${{ !(github.event_name == 'push' && github.ref == 'refs/heads/main') && inputs.accepted_build_run == ''", self.job(name))
            skipped.append(name)
        self.assertEqual(len(skipped), 8)
        self.assertIn("github.event_name == 'workflow_dispatch' && inputs.publish_release && inputs.accepted_build_run", self.job('release'))
        self.assertIn("needs.promotion_request.result == 'success'", self.job('release'))
        for name in ('Find a successful build of this exact commit',
                     'Find an accepted independent verification recheck'):
            start = reuse.index('- name: ' + name)
            section = reuse[start:].split('        env:', 1)[0]
            self.assertIn("github.event_name == 'workflow_dispatch'", section)



class RecheckLatestMainGuardTest(unittest.TestCase):
    def case(self, kind, accepted):
        from tool.test_aerove_artifact import OriginalApkRecheckTest
        fixture = OriginalApkRecheckTest()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        relative = 'docs/aerove/CHANGELOG.md'
        (fixture.root / relative).parent.mkdir(parents=True, exist_ok=True)
        (fixture.root / relative).write_text('Original release facts\n', encoding='utf-8')
        fixture.commit()
        fixture.harness = fixture.git('rev-parse', 'HEAD')
        if kind == 'existing_doc_symlink':
            blob = subprocess.run(['git', 'hash-object', '-w', '--stdin'], input='../../apps/aerove/pubspec.yaml',
                                  cwd=fixture.root, env=fixture.env, capture_output=True, text=True, check=True).stdout.strip()
            fixture.git('update-index', '--cacheinfo', f'120000,{blob},{relative}')
            fixture.git('-c', 'commit.gpgsign=false', 'commit', '-qm', 'post-selection doc symlink')
        else:
            if kind == 'new_unapproved_doc_file':
                relative = 'docs/unapproved-build-input.txt'
            (fixture.root / relative).write_text('Main documentation update\n', encoding='utf-8')
            fixture.commit()
        latest = fixture.git('rev-parse', 'HEAD')
        delta = fixture.git('diff', '--raw', fixture.harness, latest)
        fixture.git('remote', 'add', 'origin', str(fixture.root))
        tool = fixture.root / 'apps/aerove/tool'
        for name in ('aerove_artifact.py', 'aerove_version.py', 'xclash_version.py'):
            shutil.copyfile(ROOT / 'apps/aerove/tool' / name, tool / name)
        (fixture.root / 'tooling').mkdir(exist_ok=True)
        shutil.copyfile(ROOT / 'tooling/product_source.py', fixture.root / 'tooling/product_source.py')
        function = re.search(r'(?ms)^          check_main_inputs\(\) \{\n.*?^          \}', FULL)[0]
        function = '\n'.join(line[10:] for line in function.splitlines())
        self.assertIn('if test -n "$RECHECK_RUN"; then', function)
        self.assertIn('--harness "$TEST_HARNESS_SOURCE" --source "$main"', function)
        publish = run_block('Publish verified APK to Releases')
        self.assertEqual(len(re.findall(r'^check_main_inputs$', publish, re.MULTILINE)), 2)
        git = Path(shutil.which('git')).resolve()
        bash = git.parent.parent / 'bin/bash.exe' if os.name == 'nt' else shutil.which('bash')
        evidence = []
        for when in ('before_first_fetch', 'between_fetches'):
            fixture.git('branch', '-f', 'main', latest if when == 'before_first_fetch' else fixture.harness)
            environment = {**fixture.env, 'GITHUB_SHA': fixture.harness, 'RELEASE_SOURCE': fixture.harness,
                           'GITHUB_WORKSPACE': fixture.root.as_posix(), 'RUNNER_TEMP': fixture.root.as_posix(),
                           'RECHECK_RUN': '777', 'TEST_HARNESS_SOURCE': fixture.harness, 'ACCEPTED_BUILD_RUN': ''}
            script = ('set -euo pipefail\npython3() { ' + shlex.quote(Path(sys.executable).as_posix()) + ' "$@"; }\n'
                      + function + '\ncheck_main_inputs\necho FIRST_FETCH_ACCEPTED\n'
                      + 'git update-ref refs/heads/main ' + latest + '\n'
                      + 'check_main_inputs\necho SECOND_FETCH_ACCEPTED\n')
            result = subprocess.run([str(bash), '--noprofile', '--norc', '-c', script],
                                    cwd=fixture.root / 'apps/aerove', env=environment,
                                    capture_output=True, text=True)
            evidence.append(dict(kind=kind, mutationTiming=when, delta=delta,
                                 exactGuardExit=result.returncode, stdout=result.stdout, stderr=result.stderr))
            if accepted:
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('SECOND_FETCH_ACCEPTED', result.stdout)
            else:
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertNotIn('SECOND_FETCH_ACCEPTED', result.stdout)
                self.assertEqual('FIRST_FETCH_ACCEPTED' in result.stdout, when == 'between_fetches')
        if os.environ.get('RECHECK_DRIFT_EVIDENCE'):
            target = Path(os.environ['RECHECK_DRIFT_EVIDENCE']) / (kind + '.json')
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(json.dumps(evidence, indent=2) + '\n', encoding='utf-8')

    def test_rejects_existing_markdown_replaced_with_symlink_at_each_fetch(self):
        self.case('existing_doc_symlink', False)

    def test_rejects_new_non_markdown_document_at_each_fetch(self):
        self.case('new_unapproved_doc_file', False)

    def test_accepts_existing_regular_markdown_body_update_at_each_fetch(self):
        self.case('existing_regular_markdown_update', True)


if __name__ == '__main__':
    unittest.main()
