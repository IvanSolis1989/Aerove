"""Explicit source overlays and lock-resolution requests; no implicit unlocks."""
import hashlib
import json
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import shutil
from core_tests import FULL_NATIVE_SUITE_MODES, validate_policy as validate_core_tests

HASH = re.compile('[0-9a-f]{64}')
RESOURCE_HEALTH_TARGETS = ('lib', 'anytls_owned_shutdown', 'api_lifecycle', 'config_validation', 'control_plane', 'dns_construction', 'ech_lazy', 'ech_response_binding', 'general_groups', 'group_delay', 'health_round_context', 'host_policy_runtime', 'native_ech_context', 'native_observability', 'native_telemetry', 'node_delay', 'offline_scope', 'owned_runtime', 'owned_spawn', 'packet_fd', 'physical_dns', 'provider_events', 'provider_files', 'provider_groups', 'provider_projection_gate', 'provider_rules', 'proxy_runtime', 'request_policy', 'resource_fetch', 'resource_roots', 'runtime_admission', 'runtime_dialers', 'runtime_general_groups', 'runtime_provider_projection', 'runtime_providers', 'runtime_transports', 'statistics_actual_outcome', 'tcp_dns', 'transport_tasks', 'tun_driver', 'urltest_gate', 'user_request_context')

SELECTION_OWNER_MODE = "policy-runtime-selection-owner-v1"
GEO_OWNER_MODE = "policy-runtime-geo-owned-v1"
GEO_EMPTY_MODE = "policy-runtime-geo-empty-v1"
SELECTION_STALE_MODE = "policy-runtime-selection-stale-v1"
COUNTER_EPOCH_MODE = "policy-runtime-counter-epoch-v1"
COUNTER_EPOCH_OVERLAY_SHA256 = "6945ce88e2eba1a8c74110bce9e034e562f8a2a983db0e40d99c8aab00a49a6f"
COUNTER_EPOCH_MEOW_0333_STABLE_OVERLAY_SHA256 = "2b0683e96079efd0315b6a331649b647ab56fb4f60154725330aff59ab6f7bd2"
COUNTER_EPOCH_MEOW_0313_OVERLAY_SHA256 = "7889e9d6958c8680f68ea1857ce20dc5193ceef272247bc14192fb26e2e6a501"
SELECTION_STALE_OVERLAY_SHA256 = "e50a4506fe54197b97e14a34b038fed7663697cc1ef72924061377f219082dac"
GEO_EMPTY_OVERLAY_SHA256 = "9ccf9c84fa296b7ea837251837d66ebbb327894929931f001cacb6ee9af63a8f"
GEO_OWNER_OVERLAY_SHA256 = "9c9e799f482814e6b8276ef2749efb483d142f0e537ad418529dcd617c8dd655"
SELECTION_OWNER_OVERLAY_SHA256 = "ed52066f30c5067b1a95f78e4dfd2a4bd69ac10f4fc882e76965f88b1198afb4"

def validate_selection_owner_source(policy):
    """The fixed selection overlay and its stronger proof mode must travel together."""
    selection = policy.get("coreTests") == SELECTION_OWNER_MODE
    selection_source = policy.get("overlaySha256") == SELECTION_OWNER_OVERLAY_SHA256
    if selection != selection_source:
        raise ValueError("Selection owner source requires its exact approved proof mode/overlay")
    if (policy.get("coreTests")==GEO_OWNER_MODE) != (policy.get("overlaySha256")==GEO_OWNER_OVERLAY_SHA256):
        raise ValueError("Geo owner source requires its exact approved proof mode/overlay")

    if (policy.get("coreTests")==GEO_EMPTY_MODE) != (policy.get("overlaySha256")==GEO_EMPTY_OVERLAY_SHA256):
        raise ValueError("Empty Geo source requires its exact approved proof mode/overlay")

    if (policy.get("coreTests")==COUNTER_EPOCH_MODE) != (policy.get("overlaySha256") in (COUNTER_EPOCH_OVERLAY_SHA256, COUNTER_EPOCH_MEOW_0333_STABLE_OVERLAY_SHA256, COUNTER_EPOCH_MEOW_0313_OVERLAY_SHA256)):
        raise ValueError("Counter epoch source requires its exact approved proof mode/overlay")

    if (policy.get("coreTests")==SELECTION_STALE_MODE) != (policy.get("overlaySha256")==SELECTION_STALE_OVERLAY_SHA256):
        raise ValueError("Stale selection source requires its exact approved proof mode/overlay")


def digest(data):
    return hashlib.sha256(data).hexdigest()

def owned_file(root, name):
    path=PurePosixPath(name)
    if not name or path.is_absolute() or PureWindowsPath(name).drive or ':' in name or '\\' in name or '..' in path.parts:
        raise ValueError('Unsafe policy or patch path')
    target=Path(root)/path
    if not target.resolve().is_relative_to(Path(root).resolve()) or target.is_symlink():
        raise ValueError('Policy or patch path escapes owner')
    return target

def feature_boundary_command(policy):
    """Only the authored cfg-off capability admission check is an approved extra command."""
    if policy is None or 'featureBoundary' not in policy:return None
    if policy['featureBoundary']!='capabilities-no-default':raise ValueError('Unknown feature boundary check')
    return ['cargo','test','--locked','--no-default-features','--lib','capabilities::tests::','--','--test-threads=1','--nocapture']

def full_native_suite(policy):
    """The one predicate for the 42-target suite, the resource JNI source gate and the added Native test proof."""
    return policy is not None and policy.get('coreTests') in FULL_NATIVE_SUITE_MODES

def load_policy(root, *, check_resolution_seed=True):
    file=Path(root)/'build-policy.json'
    if not file.exists():return None
    raw=file.read_bytes();policy=json.loads(raw)
    required={'schema','manifestSha256','resolveLock','expectedLockBeforeSha256','targets','overlay','overlaySha256'}
    if not required.issubset(policy) or set(policy)-required-{'featureBoundary','coreTests','coreTestLockSha256'} or type(policy['schema']) is not int or policy['schema']!=1:
        raise ValueError('Unknown build policy schema or fields')
    if type(policy['resolveLock']) is not bool or any(not isinstance(policy[k],str) or not HASH.fullmatch(policy[k]) for k in ['manifestSha256','expectedLockBeforeSha256','overlaySha256']):
        raise ValueError('Invalid explicit build policy identity')
    feature_boundary_command(policy)
    validate_core_tests(policy)
    targets=policy['targets']
    if full_native_suite(policy) and tuple(targets)!=RESOURCE_HEALTH_TARGETS:
        raise ValueError('Resource/health build requires every approved Native target')
    if not isinstance(targets,list) or not targets or targets[0]!='lib' or len(set(targets))!=len(targets) or any(not isinstance(t,str) or not re.fullmatch('[a-z][a-z0-9_]*',t) for t in targets):
        raise ValueError('Invalid representative test targets')
    if digest((Path(root)/'Cargo.toml').read_bytes())!=policy['manifestSha256']:
        raise ValueError('Cargo manifest does not match approved build policy')
    if check_resolution_seed and digest((Path(root)/'Cargo.lock').read_bytes())!=policy['expectedLockBeforeSha256']:
        if policy['resolveLock']:raise ValueError('Explicit lock resolution requires the approved previous lock')
        raise ValueError('Locked build requires the approved accepted lock')
    metadata=owned_file(root,policy['overlay']).read_bytes()
    if digest(metadata)!=policy['overlaySha256']:raise ValueError('Overlay metadata identity mismatch')
    overlay=json.loads(metadata)
    if set(overlay)!={'schema','patch','patchSha256','rawFileManifestSha256','adaptedFileManifestSha256','changes','files'} or type(overlay['schema']) is not int or overlay['schema']!=1:
        raise ValueError('Unknown overlay schema or fields')
    if any(not isinstance(overlay[k],str) or not HASH.fullmatch(overlay[k]) for k in ['patchSha256','rawFileManifestSha256','adaptedFileManifestSha256']):
        raise ValueError('Invalid overlay identity')
    if digest(owned_file(root,overlay['patch']).read_bytes())!=overlay['patchSha256']:
        raise ValueError('Overlay patch identity mismatch')
    if not isinstance(overlay['files'],dict) or not isinstance(overlay['changes'],dict):raise ValueError('Invalid overlay file tables')
    for name,value in overlay['files'].items():
        owned_file(root,name)
        if not isinstance(value,str) or not HASH.fullmatch(value):raise ValueError('Invalid adapted source hash')
    for name,value in overlay['changes'].items():
        owned_file(root,name)
        if set(value)!={'beforeSha256','afterSha256'} or value['afterSha256']!=overlay['files'].get(name):raise ValueError('Invalid overlay change table')
        if value['beforeSha256'] is not None and (not isinstance(value['beforeSha256'],str) or not HASH.fullmatch(value['beforeSha256'])):raise ValueError('Invalid previous source hash')
    actual=digest(json.dumps(overlay['files'],sort_keys=True,separators=(',',':')).encode())
    if actual!=overlay['adaptedFileManifestSha256']:raise ValueError('Adapted file manifest identity mismatch')
    validate_selection_owner_source(policy)
    return dict(policy,policySha256=digest(raw),overlayMetadata=overlay)


def copy_policy_evidence(root, destination):
    """Archive validated source bodies after resolution may have changed the lock."""
    policy=load_policy(root,check_resolution_seed=False)
    if policy is None:return []
    metadata=policy['overlayMetadata']
    result=[]
    for name,expected in [(policy['overlay'],policy['overlaySha256']),(metadata['patch'],metadata['patchSha256'])]:
        source=owned_file(root,name);target=owned_file(destination,name)
        target.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(source,target)
        if digest(target.read_bytes())!=expected:raise ValueError('Archived source body identity mismatch')
        result.append(name)
    lock=Path(root)/'Cargo.lock'
    record=dict(schema=1,archiveOnly=True,resolutionSeedCheckSkippedForArchive=True,
        expectedBeforeLockSha256=policy['expectedLockBeforeSha256'],actualAfterLockSha256=digest(lock.read_bytes()) if lock.is_file() else None,
        sourcePolicySha256=policy['policySha256'],overlay=policy['overlay'],overlaySha256=policy['overlaySha256'],
        patch=metadata['patch'],patchSha256=metadata['patchSha256'])
    owned_file(destination,'source-policy-evidence.json').write_bytes((json.dumps(record,indent=2)+'\n').encode())
    return result

def decide_plan(lock_present, archive_hash, event, phase, initialize, resolve_requested=False):
    pinned=isinstance(archive_hash,str) and HASH.fullmatch(archive_hash) is not None
    if event not in ('push','workflow_dispatch') or phase not in ('','host','android'):
        raise ValueError('Unsupported explicit preflight request')
    if resolve_requested:
        if not lock_present or not pinned or initialize or phase=='android':
            raise ValueError('Explicit graph resolution is host-only and requires committed previous lock/source')
        return dict(bootstrap=False,resolve=True,android=False,proof='resolve-host-only')
    if lock_present and pinned:
        if initialize:raise ValueError('Bootstrap cannot replace an existing committed lock')
        android=event=='push' or phase=='android'
        return dict(bootstrap=False,resolve=False,android=android,proof='host-android' if android else 'host-only')
    if lock_present or archive_hash is not None:
        raise ValueError('Commit both the resolved lock and exact archive hash before locked preflight')
    if phase=='android':raise ValueError('Android requires a committed lock and archive hash')
    if event!='push' and not initialize:raise ValueError('First manual host bootstrap requires initialize_lock')
    return dict(bootstrap=True,resolve=False,android=False,proof='bootstrap-host-only')

def apply_patch(directory, patch, changes):
    """Exact byte replay, including checked /dev/null additions; no fuzz or normalization."""
    lines=patch.splitlines(keepends=True);position=0;pending={}
    while position<len(lines):
        header=lines[position];new=header==b'--- /dev/null\n'
        if not new and not header.startswith(b'--- a/'):raise ValueError('Invalid patch header')
        position+=1
        if position>=len(lines) or not lines[position].startswith(b'+++ b/'):raise ValueError('Invalid patch destination')
        name=lines[position][6:].removesuffix(b'\n').decode('utf-8');target=owned_file(directory,name)
        if not new and header!=b'--- a/'+name.encode()+b'\n':raise ValueError('Patch rename is not permitted')
        if name in pending or name not in changes:raise ValueError('Duplicate or undeclared patch file')
        expected=changes[name]
        if new:
            if target.exists() or expected['beforeSha256'] is not None:raise ValueError('New patch file must be absent')
            original=[]
        else:
            content=target.read_bytes()
            if digest(content)!=expected['beforeSha256']:raise ValueError('Patch previous source identity mismatch')
            original=content.splitlines(keepends=True)
        position+=1;result=[];consumed=0;hunks=0
        while position<len(lines) and lines[position].startswith(b'@@ '):
            match=re.fullmatch(rb'@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@\n',lines[position])
            if not match:raise ValueError('Invalid exact patch hunk')
            oldcount=int(match[2] or b'1');newcount=int(match[4] or b'1')
            start=int(match[1])-(1 if oldcount else 0);newstart=int(match[3])-(1 if newcount else 0)
            if start<consumed or start>len(original):raise ValueError('Overlapping or out of range patch hunk')
            if new and (start!=0 or oldcount!=0 or hunks):raise ValueError('New file requires one empty-source hunk')
            result.extend(original[consumed:start]);consumed=start
            if len(result)!=newstart:raise ValueError('Patch destination line offset mismatch')
            position+=1;removed=added=0;hunks+=1
            while removed<oldcount or added<newcount:
                if position>=len(lines) or lines[position][:1] not in (b' ',b'+',b'-'):raise ValueError('Incomplete patch hunk')
                line=lines[position];position+=1
                if line[:1] in (b' ',b'-'):
                    if consumed>=len(original) or original[consumed]!=line[1:]:raise ValueError('Patch context mismatch')
                    consumed+=1;removed+=1
                if line[:1] in (b' ',b'+'):result.append(line[1:]);added+=1
                if removed>oldcount or added>newcount:raise ValueError('Incorrect patch hunk counts')
        if not hunks:raise ValueError('Patch file has no hunks')
        result.extend(original[consumed:]);data=b''.join(result)
        if digest(data)!=expected['afterSha256']:raise ValueError('Patch resulting source identity mismatch')
        pending[name]=(target,data)
    if set(pending)!=set(changes):raise ValueError('Patch does not cover exact approved changes')
    for target,data in pending.values():target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data)
