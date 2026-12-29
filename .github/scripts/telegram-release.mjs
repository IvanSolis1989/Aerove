import { appendFileSync, readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { pathToFileURL } from 'node:url';

export const repository = 'IvanSolis1989/Aerove';
const channelName = 'IvanSolis89';
const channelUrl = 'https://t.me/' + channelName;
const channelPeerSha256 = '70218645ff44a130b0cd456a62fbce8ebfd1fe9cf7fadcc3c1f3f470f5a4f822';
const channelMessage = new RegExp('^' + channelUrl.replaceAll('.', '\\.') + '/[1-9][0-9]*$');
const sha = /^[a-f0-9]{40}$/;
const versionOf = tag => /^concord-v((?:0|[1-9]\d{0,8})\.(?:0|[1-9]\d{0,8})\.(?:0|[1-9]\d{0,8}))$/.exec(tag ?? '')?.[1];
const releaseUrl = tag => 'https://github.com/' + repository + '/releases/tag/' + tag;

function isStableRelease(release, tag) {
  return Boolean(versionOf(tag) && release?.tag_name === tag && Number.isSafeInteger(release.id) && release.id > 0 &&
    release.draft === false && release.prerelease === false && Number.isFinite(Date.parse(release.published_at)) &&
    release.html_url === releaseUrl(tag));
}

export function formatMessage(release) {
  return 'AEROVE v' + versionOf(release.tag_name) + '\n' + releaseUrl(release.tag_name);
}

export async function selectRelease(eventName, event, tag, api) {
  if (event?.repository?.full_name !== repository || event.repository.default_branch !== 'main') {
    throw new Error('Notifications are restricted to the official repository and its default branch');
  }
  let release;
  if (eventName === 'release' && event.action === 'published') {
    if (!isStableRelease(event.release, event.release?.tag_name)) return null;
    tag = event.release.tag_name;
    release = await api('/releases/' + event.release.id);
    if (release.id !== event.release.id) throw new Error('Release identity changed after publication');
  } else if (eventName === 'workflow_dispatch') {
    if (!versionOf(tag)) throw new Error('An exact stable Concord release tag is required');
    release = await api('/releases/tags/' + tag);
  } else {
    throw new Error('Unsupported Telegram notification event');
  }
  if (!isStableRelease(release, tag)) throw new Error('The requested Release is not a published stable release');

  verifyAndroidAssets(release);
  return release;
}

function verifyAndroidAssets(release) {
  if (!Array.isArray(release.assets) ||
      release.assets.some(asset => typeof asset?.name !== 'string' || !asset.name) ||
      new Set(release.assets.map(asset => asset.name.toLowerCase())).size !== release.assets.length) {
    throw new Error('Published Release has duplicate or invalid attachment names');
  }

  const prefix = 'AEROVE-Concord-' + versionOf(release.tag_name) + '-android-';
  const architectures = release.tag_name === 'concord-v0.2.0' ? ['arm64'] : ['arm64', 'armv7', 'amd64'];
  const expected = new Set(architectures.map(arch => prefix + arch + '.apk'));
  const androidAssets = release.assets.filter(asset => asset.name.toLowerCase().startsWith(prefix.toLowerCase()));
  const base = 'https://github.com/' + repository + '/releases/download/' + release.tag_name + '/';
  if (androidAssets.length !== expected.size || androidAssets.some(asset =>
    !expected.has(asset.name) || asset.state !== 'uploaded' || !Number.isSafeInteger(asset.size) || asset.size < 1 ||
    !/^sha256:[a-f0-9]{64}$/.test(asset.digest || '') || asset.browser_download_url !== base + asset.name)) {
    throw new Error('Published Release does not have a complete verified set of official Android APK metadata');
  }
}

export async function trustedReleaseCommit(release, trustedSha, api) {
  if (!sha.test(trustedSha || '')) throw new Error('Missing immutable checkout of trusted main code');
  const commit = await api('/commits/' + encodeURIComponent('tags/' + release.tag_name));
  if (!sha.test(commit.sha || '')) throw new Error('Release tag does not resolve to an immutable commit');
  if (commit.sha !== trustedSha) {
    const ancestry = await api('/compare/' + commit.sha + '...' + trustedSha);
    if (ancestry.merge_base_commit?.sha !== commit.sha || !['ahead', 'identical'].includes(ancestry.status)) {
      throw new Error('Release tag does not belong to the trusted main history');
    }
  }
  return commit.sha;
}

// Keep the historical context so changing the message format cannot resend an old release.
const receiptContext = release => 'telegram/olympus/files-release-' + release.id;

export async function findReceipt(release, commit, api) {
  for (let page = 1; ; page++) {
    const statuses = await api('/commits/' + commit + '/statuses?per_page=100&page=' + page);
    if (!Array.isArray(statuses)) throw new Error('Invalid commit status history');
    const receipt = statuses.find(status => status.context === receiptContext(release));
    if (receipt || statuses.length < 100) return receipt;
  }
}

function isOfficialChannel(channel) {
  return Number.isSafeInteger(channel?.id) && channel.type === 'channel' &&
    channel.username?.toLowerCase() === channelName.toLowerCase() &&
    createHash('sha256').update(String(channel.id)).digest('hex') === channelPeerSha256;
}

export async function verifyDestination(telegram, isChannel = isOfficialChannel) {
  const channel = await telegram('getChat', { chat_id: '@' + channelName });
  if (!isChannel(channel)) throw new Error('Telegram channel identity verification failed');
  const bot = await telegram('getMe', {});
  if (!bot.is_bot || !Number.isSafeInteger(bot.id)) throw new Error('Unexpected Telegram bot identity');
  const member = await telegram('getChatMember', { chat_id: channel.id, user_id: bot.id });
  if (!(member.status === 'creator' || (member.status === 'administrator' && member.can_post_messages))) {
    throw new Error('The bot must have permission to post in the official channel');
  }
  return channel.id;
}

export async function publishRelease({
  release, commit, api, telegram, destination = verifyDestination,
}) {
  const receipt = await findReceipt(release, commit, api);
  if (receipt?.state === 'success') {
    if (!channelMessage.test(receipt.target_url || '')) throw new Error('Existing delivery receipt has no valid channel message URL');
    return { skipped: true, url: receipt.target_url };
  }
  if (receipt) {
    throw new Error('Previous Telegram delivery may have succeeded. Inspect the official channel; refusing to resend.');
  }

  const targetId = await destination(telegram);
  const context = receiptContext(release);
  const path = '/statuses/' + commit;
  await api(path, { state: 'pending', context, description: 'Telegram delivery started; no automatic resend' });
  const text = formatMessage(release);
  const message = await telegram('sendMessage', { chat_id: targetId, text });
  if (!Number.isSafeInteger(message?.message_id) || message.message_id < 1 ||
      message.chat?.id !== targetId || message.text !== text) {
    throw new Error('Telegram returned an invalid receipt for the release announcement');
  }
  const url = channelUrl + '/' + message.message_id;
  await api(path, { state: 'success', context, description: 'Telegram announcement delivered', target_url: url });
  return { delivered: true, url };
}

function githubApi(env, fetcher) {
  return async (path, body) => {
    const attempts = body ? 1 : 3;
    for (let attempt = 0; attempt < attempts; attempt++) {
      let response;
      try {
        response = await fetcher('https://api.github.com/repos/' + repository + path, {
          method: body ? 'POST' : 'GET', redirect: 'error',
          headers: {
            Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28',
            ...(env.GH_TOKEN ? { Authorization: 'Bearer ' + env.GH_TOKEN } : {}),
            ...(body ? { 'Content-Type': 'application/json' } : {}),
          },
          ...(body ? { body: JSON.stringify(body) } : {}),
          signal: AbortSignal.timeout(30_000),
        });
      } catch {
        if (attempt + 1 === attempts) throw new Error('GitHub request failed for ' + path);
      }
      if (response?.ok) return response.json();
      if (response && response.status < 500 && response.status !== 429) {
        throw new Error('GitHub returned HTTP ' + response.status + ' for ' + path);
      }
      if (attempt + 1 < attempts) await new Promise(resolve => setTimeout(resolve, 1_000 * (attempt + 1)));
    }
    throw new Error('GitHub request failed for ' + path);
  };
}

async function telegramRequest(method, body, env, fetcher) {
  if (!env.TELEGRAM_BOT_TOKEN?.trim()) throw new Error('Missing Actions Secret: TELEGRAM_BOT_TOKEN');
  let response, data;
  try {
    response = await fetcher('https://api.telegram.org/bot' + env.TELEGRAM_BOT_TOKEN.trim() + '/' + method, {
      method: 'POST', redirect: 'error', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body), signal: AbortSignal.timeout(30_000),
    });
    data = await response.json();
  } catch {
    throw new Error('Telegram ' + method + ' failed');
  }
  if (!response.ok || !data.ok) throw new Error('Telegram ' + method + ' returned error ' + (data.error_code || response.status));
  return data.result;
}

export async function main(env = process.env, fetcher = fetch) {
  if (env.GITHUB_REPOSITORY !== repository) throw new Error('Notifications are restricted to the official repository');
  const eventName = env.GITHUB_EVENT_NAME;
  const event = JSON.parse(readFileSync(env.GITHUB_EVENT_PATH, 'utf8'));
  const mode = eventName === 'workflow_dispatch' ? (env.NOTIFY_MODE || 'preview') : 'send';
  if (!['preview', 'send'].includes(mode)) throw new Error('Unknown notification mode');
  if (eventName === 'workflow_dispatch' && env.GITHUB_REF !== 'refs/heads/main') {
    throw new Error('Manual notification must use trusted main');
  }
  const api = githubApi(env, fetcher);
  const release = await selectRelease(eventName, event, env.RELEASE_TAG, api);
  let result;
  if (!release) {
    result = { skipped: true, reason: 'No published stable Concord release in this event' };
  } else {
    if (eventName === 'release' && env.GITHUB_REF !== 'refs/tags/' + release.tag_name) {
      throw new Error('Release event ref does not match the stable tag');
    }
    const commit = await trustedReleaseCommit(release, env.RELEASE_TRUSTED_SHA, api);
    if (mode === 'preview') {
      const receipt = await findReceipt(release, commit, api);
      result = { preview: formatMessage(release), receipt: receipt?.state || 'absent' };
    } else {
      result = await publishRelease({ release, commit, api,
        telegram: (method, body) => telegramRequest(method, body, env, fetcher) });
    }
  }
  console.log(result.preview || JSON.stringify(result));
  if (env.GITHUB_STEP_SUMMARY && result.url) {
    appendFileSync(env.GITHUB_STEP_SUMMARY, '\n### Telegram release notification\n\n[View channel message](' + result.url + ')\n');
  }
  return result;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => { console.error(error.message); process.exitCode = 1; });
}
