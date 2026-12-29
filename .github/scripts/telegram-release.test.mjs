import assert from 'node:assert/strict';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {
  findReceipt, formatMessage, main, publishRelease, repository, selectRelease, trustedReleaseCommit, verifyDestination,
} from './telegram-release.mjs';

const tag = 'concord-v0.2.0';
const url = 'https://github.com/' + repository + '/releases/tag/' + tag;
const text = 'AEROVE v0.2.0\n' + url;
const assetName = 'AEROVE-Concord-0.2.0-android-arm64.apk';
const asset = { name: assetName, state: 'uploaded', size: 51_592_119, digest: 'sha256:' + 'a'.repeat(64),
  browser_download_url: 'https://github.com/' + repository + '/releases/download/' + tag + '/' + assetName };
const release = { id: 94, tag_name: tag, html_url: url, draft: false, prerelease: false,
  published_at: '2026-12-29T04:19:18Z', body: 'This release summary must not appear.', assets: [asset] };
const event = { repository: { full_name: repository, default_branch: 'main' }, action: 'published', release };
const commit = 'b'.repeat(40);
const trustedSha = 'c'.repeat(40);
const context = 'telegram/olympus/files-release-94';
const never = () => assert.fail('unexpected outbound operation');

test('announcement is exactly the AEROVE version and the official Release URL', () => {
  assert.equal(formatMessage(release), text);
});

test('only a published stable Release in the official repository may be selected', async () => {
  const api = async () => release;
  assert.equal(await selectRelease('release', event, '', api), release);
  assert.equal(await selectRelease('workflow_dispatch', event, tag, api), release);
  for (const unavailable of [{ prerelease: true }, { draft: true }, { tag_name: 'v0.2.0' }, { published_at: null }]) {
    assert.equal(await selectRelease('release', { ...event, release: { ...release, ...unavailable } }, '', never), null);
  }
  await assert.rejects(selectRelease('push', event, '', never), /Unsupported/);
  await assert.rejects(selectRelease('pull_request', event, '', never), /Unsupported/);
  await assert.rejects(selectRelease('workflow_run', event, '', never), /Unsupported/);
  await assert.rejects(selectRelease('release', { ...event, action: 'edited' }, '', never), /Unsupported/);
  await assert.rejects(selectRelease('workflow_dispatch', event, '', never), /exact stable/);
  await assert.rejects(selectRelease('workflow_dispatch', event, tag,
    async () => ({ ...release, prerelease: true })), /not a published stable release/);
  await assert.rejects(selectRelease('release', { ...event,
    repository: { full_name: 'IvanSolis1989/Other', default_branch: 'main' } }, '', never), /official repository/);
});

test('checks exact official APK metadata and accepts supplemental desktop assets on the same Release', async () => {
  const desktop = { name: 'AEROVE-Concord-0.2.0-windows-amd64-setup.exe', state: 'starter', size: 0 };
  const withDesktop = { ...release, assets: [desktop, asset] };
  assert.equal(await selectRelease('release', event, '', async () => withDesktop), withDesktop);
  for (const assets of [
    [],
    [{ ...asset, name: 'renamed.apk' }],
    [{ ...asset, browser_download_url: asset.browser_download_url.replace(tag, 'concord-v0.2.1') }],
    [{ ...asset, browser_download_url: 'https://untrusted.example/' + assetName }],
    [{ ...asset, digest: 'missing' }],
    [{ ...asset, state: 'new' }],
    [asset, { ...asset, name: asset.name.toLowerCase() }],
    [asset, { ...asset, name: 'AEROVE-Concord-0.2.0-android-armv7.apk' }],
    [asset, { ...desktop }, { ...desktop }],
  ]) {
    await assert.rejects(selectRelease('release', event, '', async () => ({ ...release, assets })),
      /Android APK metadata|duplicate or invalid attachment names/);
  }
});

test('requires three complete Android ABIs for later stable releases without requiring desktop assets', async () => {
  const nextTag = 'concord-v0.2.1';
  const assets = ['arm64', 'armv7', 'amd64'].map(abi => {
    const name = 'AEROVE-Concord-0.2.1-android-' + abi + '.apk';
    return { ...asset, name, browser_download_url: 'https://github.com/' + repository + '/releases/download/' + nextTag + '/' + name };
  });
  const next = { ...release, tag_name: nextTag, html_url: 'https://github.com/' + repository + '/releases/tag/' + nextTag, assets };
  assert.equal(await selectRelease('workflow_dispatch', event, nextTag, async () => next), next);
  for (const incomplete of [
    assets.slice(0, 1),
    assets.slice(0, 2),
    [{ ...assets[0], state: 'starter', size: 0 }, assets[1], assets[2]],
    [...assets, { ...assets[0], name: 'AEROVE-Concord-0.2.1-android-extra.apk' }],
  ]) {
    await assert.rejects(selectRelease('workflow_dispatch', event, nextTag,
      async () => ({ ...next, assets: incomplete })), /complete verified set/);
  }
});

test('requires precise tag source ancestry from the exact trusted main checkout', async () => {
  const paths = [];
  const api = async route => {
    paths.push(route);
    return route.startsWith('/commits') ? { sha: commit } : { status: 'ahead', merge_base_commit: { sha: commit } };
  };
  assert.equal(await trustedReleaseCommit(release, trustedSha, api), commit);
  assert.deepEqual(paths, ['/commits/tags%2Fconcord-v0.2.0', '/compare/' + commit + '...' + trustedSha]);
  await assert.rejects(trustedReleaseCommit(release, trustedSha, async route => route.startsWith('/commits') ?
    { sha: commit } : { status: 'diverged' }), /trusted main history/);
});

test('finds the historical receipt on later commit-status pages', async () => {
  const pages = [];
  const receipt = { context, state: 'pending' };
  const found = await findReceipt(release, commit, async route => {
    pages.push(route);
    return route.endsWith('page=1') ? Array.from({ length: 100 }, () => ({ context: 'other' })) : [receipt];
  });
  assert.equal(found, receipt);
  assert.equal(pages.length, 2);
});

test('never contacts the bot again for an old successful or uncertain delivery', async () => {
  const success = { context, state: 'success', target_url: 'https://t.me/IvanSolis89/42' };
  const params = { release, commit, destination: never, telegram: never };
  assert.equal((await publishRelease({ ...params, api: async () => [success] })).skipped, true);
  await assert.rejects(publishRelease({ ...params, api: async () => [{ context, state: 'pending' }] }), /refusing to resend/);
});

test('sends one plain two-line message with Telegram link previews left enabled after pending is recorded', async () => {
  const operations = [];
  const receipts = [];
  const target = -1001234567890;
  const args = {
    release, commit,
    destination: async () => target,
    api: async (route, body) => {
      if (!body) return receipts;
      assert.equal(route, '/statuses/' + commit);
      operations.push(body.state);
      receipts.unshift(body);
    },
    telegram: async (method, body) => {
      operations.push(method);
      assert.equal(receipts[0].state, 'pending');
      assert.equal(method, 'sendMessage');
      assert.deepEqual(body, { chat_id: target, text });
      return { message_id: 42, chat: { id: target }, text };
    },
  };
  assert.equal((await publishRelease(args)).delivered, true);
  assert.equal((await publishRelease(args)).skipped, true);
  assert.deepEqual(operations, ['pending', 'sendMessage', 'success']);
});

test('rejects the wrong channel before pending and stops after an ambiguous send', async () => {
  const receipts = [];
  const target = -1001234567890;
  const api = async (route, body) => { if (!body) return receipts; receipts.unshift(body); };
  const args = { release, commit, api };
  await assert.rejects(publishRelease({ ...args, telegram: async method => {
    assert.equal(method, 'getChat');
    return { id: target, type: 'channel', username: 'IvanSolis89' };
  } }), /channel identity verification failed/);
  assert.deepEqual(receipts, []);
  await assert.rejects(publishRelease({ ...args, destination: async () => target, telegram: async () => {
    throw new Error('ambiguous send');
  } }), /ambiguous send/);
  assert.deepEqual(receipts.map(receipt => receipt.state), ['pending']);
  await assert.rejects(publishRelease({ ...args, destination: never, telegram: never }), /refusing to resend/);
});

test('checks posting permission with read-only Telegram methods before creating pending', async () => {
  const calls = [];
  const receipts = [];
  const telegram = async method => {
    calls.push(method);
    if (method === 'getChat') return { id: -1001234567890 };
    if (method === 'getMe') return { is_bot: true, id: 753 };
    if (method === 'getChatMember') return { status: 'administrator', can_post_messages: false };
    assert.fail('must not send');
  };
  await assert.rejects(publishRelease({ release, commit, telegram,
    api: async (_path, status) => { if (status) receipts.push(status); else return []; },
    destination: () => verifyDestination(telegram, () => true),
  }), /permission to post/);
  assert.deepEqual(calls, ['getChat', 'getMe', 'getChatMember']);
  assert.deepEqual(receipts, []);
});

test('rejects a message receipt from a different peer or with different text', async () => {
  const target = -1001234567890;
  for (const message of [
    { message_id: 42, chat: { id: target - 1 }, text },
    { message_id: 42, chat: { id: target }, text: text + '\nextra' },
  ]) {
    const receipts = [];
    const api = async (route, body) => { if (!body) return receipts; receipts.unshift(body); };
    await assert.rejects(publishRelease({ release, commit, api, destination: async () => target,
      telegram: async () => message }), /invalid receipt/);
    assert.deepEqual(receipts.map(receipt => receipt.state), ['pending']);
  }
});

test('preview is read-only and never calls a bot or fetches Release attachments', async t => {
  const directory = await mkdtemp(path.join(tmpdir(), 'telegram-release-preview-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  const eventPath = path.join(directory, 'event.json');
  await writeFile(eventPath, JSON.stringify(event));
  const requests = [];
  const result = await main({
    GITHUB_REPOSITORY: repository, GITHUB_EVENT_PATH: eventPath, GITHUB_REF: 'refs/heads/main',
    GITHUB_EVENT_NAME: 'workflow_dispatch', NOTIFY_MODE: 'preview', RELEASE_TAG: tag,
    RELEASE_TRUSTED_SHA: commit, TELEGRAM_BOT_TOKEN: 'synthetic',
  }, async (endpoint, options) => {
    const request = new URL(endpoint);
    assert.equal(request.hostname, 'api.github.com');
    assert.equal(options.method, 'GET');
    requests.push(request.pathname);
    if (request.pathname.endsWith('/commits/tags%2Fconcord-v0.2.0')) return Response.json({ sha: commit });
    if (request.pathname.endsWith('/statuses')) return Response.json([]);
    return Response.json(release);
  });
  assert.deepEqual(result, { preview: text, receipt: 'absent' });
  assert.equal(requests.length, 3);
});
