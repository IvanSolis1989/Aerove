"""Run AEROVE commands from its application root and check the workspace layout."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'apps/aerove-concord'
PUBLIC_DIRECTORIES = {'.agents', '.claude', '.codex', '.github', 'apps', 'docs', 'tooling', 'website'}
DOC_AREAS = {'shared', 'aerove-concord', 'development', 'i18n', 'assets'}
ROOT_FILES = {'AGENTS.md', 'README.md', 'LICENSE', 'Makefile', '.gitignore', '.gitattributes',
              '.gitmodules', '.pre-commit-config.yaml', '.mcp.json'}
WORKSPACE_ENTRIES = (
    APP / 'pubspec.yaml', APP / 'build_config.yaml', APP / 'README.md', APP / 'LICENSE',
    ROOT / 'docs/README.md', ROOT / 'docs/aerove-concord/README.md',
    ROOT / 'docs/development/README.md',
)


def check_flutter_installer(errors):
    flutter = ROOT / '.github/actions/flutter'
    manifest = flutter / 'SOURCES.json'
    action_yaml = flutter / 'action.yaml'
    for path in (manifest, action_yaml):
        if not path.is_file():
            errors.append(f'Missing Flutter installer entry: {path.relative_to(ROOT).as_posix()}')
    if not manifest.is_file() or not action_yaml.is_file():
        return

    installer = json.loads(manifest.read_text(encoding='utf-8'))
    for source in installer['files']:
        path = (flutter / source['path']).resolve()
        if not path.is_relative_to(flutter.resolve()) or not path.is_file():
            errors.append(f'Invalid Flutter installer source: {source["path"]}')
        elif hashlib.sha256(path.read_bytes()).hexdigest() != source['sha256']:
            errors.append(f'Flutter installer differs from its source manifest: {source["path"]}')
    for action in re.findall(r'uses:\s+(\S+)', action_yaml.read_text(encoding='utf-8')):
        if not re.fullmatch(r'[\w.-]+/[\w./-]+@[0-9a-f]{40}', action):
            errors.append(f'Flutter installer contains an unpinned nested action: {action}')


def check():
    files = subprocess.check_output(
        ['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z'], cwd=ROOT,
    ).decode('utf-8').split('\0')
    files = sorted({name for name in files if name and (ROOT / name).exists()})
    errors = []
    for name in files:
        parts = Path(name).parts
        if len(parts) == 1 and name not in ROOT_FILES:
            errors.append(f'Unexpected public root file: {name}')
        elif len(parts) > 1 and parts[0] not in PUBLIC_DIRECTORIES:
            errors.append(f'Unexpected public root directory: {parts[0]}')
        if parts[0] == 'apps' and len(parts) > 1 and parts[1] != APP.name:
            errors.append(f'Unexpected application path: {name}')
        if parts[0] == 'docs' and len(parts) > 1 and parts[1] not in DOC_AREAS | {'README.md'}:
            errors.append(f'Unclassified document: {name}')
    for path in WORKSPACE_ENTRIES:
        if not path.is_file():
            errors.append(f'Missing workspace entry: {path.relative_to(ROOT).as_posix()}')
    check_flutter_installer(errors)
    for name in files:
        if not name.endswith('.md') or not (name.startswith(('docs/', '.agents/')) or name in ROOT_FILES):
            continue
        content = (ROOT / name).read_text(encoding='utf-8')
        for target in re.findall(r'!?\[[^\]\n]*\]\(([^\s)]+)(?:\s+[^)]*)?\)', content):
            if ':' in target or target.startswith(('#', '/')) or '<' in target:
                continue
            target = target.partition('#')[0]
            if target and not (ROOT / name).parent.joinpath(target).exists():
                errors.append(f'Broken local link: {name} -> {target}')
    if errors:
        print('\n'.join(sorted(set(errors))), file=sys.stderr)
        return 1
    print(json.dumps({'product': APP.relative_to(ROOT).as_posix(),
                      'publicRootDirectories': sorted({Path(name).parts[0] for name in files if len(Path(name).parts) > 1}),
                      'checkedFiles': len(files), 'layout': 'valid'}, ensure_ascii=False))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('check')
    run = commands.add_parser('run')
    run.add_argument('target', choices=(APP.name,))
    run.add_argument('arguments', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.command == 'check':
        return check()
    arguments = args.arguments[1:] if args.arguments[:1] == ['--'] else args.arguments
    if not arguments:
        parser.error(f'{args.command} requires a command after the target name')
    executable = shutil.which(arguments[0])
    if executable is None:
        parser.exit(127, f'Tool not found: {arguments[0]}\n')
    return subprocess.call([executable, *arguments[1:]], cwd=APP)


if __name__ == '__main__':
    raise SystemExit(main())
