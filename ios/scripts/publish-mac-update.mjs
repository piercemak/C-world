import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import { createHash, createPublicKey, verify } from 'node:crypto';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
function run(command, args, options = {}) {
  const result = spawnSync(command, args, { encoding: 'utf8', ...options });
  if (result.status !== 0) throw new Error(`${command} failed: ${result.stderr || result.stdout || result.error}`);
  return (result.stdout || '').trim();
}
function prepare(installer) {
  if (!installer.endsWith('.dmg') || !fs.existsSync(installer + '.json')) {
    throw new Error('Usage: node ios/scripts/publish-mac-update.mjs <packaged.dmg> [--publish]');
  }
  const config = JSON.parse(fs.readFileSync(installer + '.json', 'utf8'));
  const { version, build, publicKey, keychainAccount, githubRepository, feedURL } = config;
  const products = {
    'com.cearaworld.cworld.mac.local': ['SeedSpace', 'appcast.xml', 'CearaWorld.dmg', 'SHA256SUMS.txt'],
    'com.cearaworld.seedspace.monterey': ['SeedSpace-Monterey', 'monterey.xml', 'SeedSpace-Monterey.dmg', 'SHA256SUMS-Monterey.txt'],
    'com.cearaworld.catalyst.personal': ['CearaWorld', 'cearaworld.xml', 'CearaWorld-for-Mac.dmg', 'SHA256SUMS-CearaWorld.txt']
  };
  if (!Object.hasOwn(products, config.bundleID)) throw new Error('Unknown Catalyst edition.');
  const [product, feedFile, stableName, checksumName] = products[config.bundleID];
  if (!/^\d+\.\d+\.\d+$/.test(version) || !Number.isSafeInteger(build) || build < 2 ||
      githubRepository !== 'piercemak/C-world' ||
      feedURL !== `https://raw.githubusercontent.com/${githubRepository}/mac-updates/${feedFile}`) {
    throw new Error('Unsupported release metadata; verify the version, build, repository, and feed URL.');
  }
  const sparkle = run('bash', [path.join(root, 'ios/scripts/prepare-sparkle.sh')]);
  const sparklePrivateKey = process.env.SPARKLE_ED_KEY?.trim();
  if (sparklePrivateKey) {
    // CI publishes with the protected Sparkle Ed25519 seed instead of a local Keychain item.
    // The public key is still verified independently below against the generated feed.
  } else if (run(path.join(sparkle, 'bin/generate_keys'), ['--account', keychainAccount, '-p']) !== publicKey) {
    throw new Error('The signing key in Keychain does not match this app. Do not generate a replacement key.');
  }
  const tag = `mac-catalyst-${version}-${build}`;
  const directory = path.join(root, 'dist/catalyst/publish', tag, product);
  fs.mkdirSync(directory, { recursive: true });
  const name = `${product}-${version}-${build}.dmg`;
  const archive = path.join(directory, name);
  const stableArchive = path.join(path.dirname(directory), stableName);
  const digest = createHash('sha256').update(fs.readFileSync(installer)).digest('hex');
  if (fs.existsSync(archive) && createHash('sha256').update(fs.readFileSync(archive)).digest('hex') !== digest) {
    throw new Error('This release version was already prepared with different contents. Increment the build number.');
  }
  fs.copyFileSync(installer, archive);
  fs.copyFileSync(path.join(root, 'ios/LocalMac/release-notes.txt'), archive.replace(/\.dmg$/, '.txt'));
  const appcastArgs = [
    '--maximum-deltas', '0', '--embed-release-notes',
    '--download-url-prefix', `https://github.com/${githubRepository}/releases/download/${tag}/`, directory
  ];
  if (sparklePrivateKey) {
    appcastArgs.unshift('--ed-key-file', '-');
    run(path.join(sparkle, 'bin/generate_appcast'), appcastArgs, {
      input: `${sparklePrivateKey}\n`,
      stdio: ['pipe', 'inherit', 'pipe']
    });
  } else {
    appcastArgs.unshift('--account', keychainAccount);
    run(path.join(sparkle, 'bin/generate_appcast'), appcastArgs, { stdio: ['ignore', 'inherit', 'pipe'] });
  }
  const feedPath = path.join(directory, feedFile);
  const feed = fs.readFileSync(feedPath);
  if (!feed.toString().includes('sparkle:edSignature=') || !feed.toString().includes(`<sparkle:version>${build}</sparkle:version>`)) {
    throw new Error('Generated feed is missing its update signature or expected build number.');
  }
  const signingKey = createPublicKey({
    key: Buffer.concat([Buffer.from('302a300506032b6570032100', 'hex'), Buffer.from(publicKey, 'base64')]),
    format: 'der', type: 'spki'
  });
  const feedSignature = feed.toString().match(/edSignature: ([^\n]+)\nlength: (\d+)/);
  const archiveSignature = feed.toString().match(/sparkle:edSignature="([^"]+)"/)?.[1];
  if (!feedSignature || !archiveSignature ||
      !verify(null, feed.subarray(0, Number(feedSignature[2])), signingKey, Buffer.from(feedSignature[1], 'base64')) ||
      !verify(null, fs.readFileSync(archive), signingKey, Buffer.from(archiveSignature, 'base64'))) {
    throw new Error('Independent signature verification failed. Nothing was published.');
  }
  fs.writeFileSync(path.join(directory, checksumName), `${digest}  ${name}\n`);
  fs.copyFileSync(archive, stableArchive);
  console.log(`Prepared signed release: ${directory}`);
  return { tag, version, build, githubRepository, feed, feedFile, name, stableName,
    assets: [[archive, 'application/x-apple-diskimage'], [stableArchive, 'application/x-apple-diskimage'], [path.join(directory, checksumName), 'text/plain']] };
}

const editions = process.argv.slice(2).filter(arg => arg !== '--publish').map(file => prepare(path.resolve(file)));
if (!editions.length || editions[0].feedFile !== 'appcast.xml' && editions.length > 1) throw new Error('Pass the regular DMG first when publishing both editions.');
const { version, build, tag, githubRepository } = editions[0];
if (new Set(editions.map(e => e.feedFile)).size !== editions.length || editions.some(e => e.tag !== tag)) {
  throw new Error('Paired editions must have distinct feeds and identical release versions.');
}
const publish = process.argv.includes('--publish');
if (!publish) {
  console.log('Nothing uploaded. Add --publish to upload the release and publish the signed feed.');
  process.exit(0);
}

// CI supplies GITHUB_TOKEN; local publishing can continue using the existing credential helper.
let token = process.env.GITHUB_TOKEN?.trim();
if (!token) {
  const credential = run('git', ['credential', 'fill'], {
    input: 'protocol=https\nhost=github.com\n\n',
    env: { ...process.env, GIT_TERMINAL_PROMPT: '0' }
  });
  token = credential.split('\n').find(line => line.startsWith('password='))?.slice(9);
}
if (!token) throw new Error('No GitHub credential is available for publishing.');
const headers = { Authorization: `Bearer ${token}`, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28' };
const base = `https://api.github.com/repos/${githubRepository}`;
async function api(route, method = 'GET', body, allow404 = false) {
  const response = await fetch(base + route, { method, headers: { ...headers, 'Content-Type': 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body) });
  if (allow404 && response.status === 404) return null;
  if (response.status === 204) return null;
  const data = await response.json();
  if (!response.ok) throw Object.assign(new Error(`GitHub ${method} ${route}: ${response.status} ${data.message || ''}`), { status: response.status });
  return data;
}
const branch = 'mac-updates';
const ref = await api('/git/ref/heads/' + branch, 'GET', undefined, true);
const parent = ref?.object.sha || (await api('/git/ref/heads/main')).object.sha;
for (const edition of editions) {
  const existing = await api(`/contents/${edition.feedFile}?ref=${parent}`, 'GET', undefined, true);
  if (!existing) continue;
  const xml = Buffer.from(existing.content, 'base64').toString();
  const builds = [...xml.matchAll(/<sparkle:version>(\d+)<\/sparkle:version>/g)].map(m => Number(m[1]));
  if (builds.some(b => b > build)) throw new Error('Refusing to roll back a published feed.');
}
let release = await api(`/releases/tags/${tag}`, 'GET', undefined, true);
// A draft may not yet have a tag ref, so the by-tag endpoint can return 404.
if (!release) {
  for (let page = 1; ; page++) {
    const candidates = await api(`/releases?per_page=100&page=${page}`);
    release = candidates.find(candidate => candidate.tag_name === tag);
    if (release || candidates.length < 100) break;
  }
}
if (!release && editions[0].feedFile !== 'appcast.xml') throw new Error('Publish the regular installer for this release first.');
if (!release) {
  release = await api('/releases', 'POST', {
    tag_name: tag, target_commitish: process.env.GITHUB_SHA || 'main', name: `SeedSpace Mac ${version} (build ${build})`,
    body: fs.readFileSync(path.join(root, 'ios/LocalMac/release-notes.txt'), 'utf8') + '\n\nCearaWorld-for-Mac.dmg installs the CearaWorld edition. CearaWorld.dmg installs SeedSpace. Both support macOS 14+ (Intel and Apple Silicon).' + (editions.some(e => e.feedFile === 'monterey.xml') ? ' SeedSpace-Monterey.dmg supports macOS 12+ (Intel).' : '') + ' Locally signed; not Apple-notarized. CWorld login required.\n',
    draft: true, prerelease: false
  });
}
for (const [file, type] of editions.flatMap(edition => edition.assets)) {
  const filename = path.basename(file);
  const bytes = fs.statSync(file).size;
  const sha = createHash('sha256').update(fs.readFileSync(file)).digest('hex');
  const url = release.upload_url.replace(/\{.*$/, '') + '?name=' + encodeURIComponent(filename);
  const matches = asset => asset?.state === 'uploaded' && asset.size === bytes && asset.digest === `sha256:${sha}`;
  for (let attempt = 1; ; attempt++) {
    try {
      // A broken connection can occur after GitHub has already accepted the bytes.
      const assets = await api(`/releases/${release.id}/assets?per_page=100`);
      const existing = assets.find(asset => asset.name === filename);
      if (matches(existing)) {
        console.log(`Verified on GitHub: ${filename}`);
        break;
      }
      if (existing) {
        if (!release.draft || existing.state !== 'starter' || existing.size !== 0) {
          throw new Error(`Existing GitHub asset does not match ${filename}; inspect the release.`);
        }
        await api(`/releases/assets/${existing.id}`, 'DELETE');
      }
      console.log(`Uploading ${filename} (${Math.round(bytes / 1024 / 1024)} MiB), attempt ${attempt}…`);
      const response = await fetch(url, {
        method: 'POST', headers: { ...headers, 'Content-Type': type, 'Content-Length': String(bytes) },
        body: fs.createReadStream(file), duplex: 'half'
      });
      if (!response.ok) {
        await response.body?.cancel();
        throw Object.assign(new Error(`Upload HTTP ${response.status}`), { status: response.status });
      }
      if (!matches(await response.json())) throw new Error(`GitHub checksum verification failed for ${filename}`);
      break;
    } catch (error) {
      const transient = error instanceof TypeError || [408, 422, 429, 500, 502, 503, 504].includes(error.status);
      if (!transient || attempt >= 5) throw error;
      console.warn(`Retrying ${filename} after ${error.cause?.code || error.message}`);
      await new Promise(resolve => setTimeout(resolve, 2000 * 2 ** (attempt - 1)));
    }
  }
}
if (release.draft) release = await api(`/releases/${release.id}`, 'PATCH', { draft: false, prerelease: false });
for (const {name, stableName} of editions) {
  for (const url of [`https://github.com/${githubRepository}/releases/download/${tag}/${name}`,
                     `https://github.com/${githubRepository}/releases/latest/download/${stableName}`]) {
    const check = await fetch(url, { method: 'HEAD' });
    if (!check.ok) throw new Error('Installer unavailable, feeds held back: ' + url);
  }
}
// Both signed feeds become visible in a single fast-forward branch update.
const baseCommit = await api('/git/commits/' + parent);
const tree = await api('/git/trees', 'POST', {
  base_tree: baseCommit.tree.sha,
  tree: editions.map(e => ({ path: e.feedFile, mode: '100644', type: 'blob', content: e.feed.toString('utf8') }))
});
const commit = await api('/git/commits', 'POST', {
  message: `Publish signed SeedSpace feeds for ${version} (${build})`, tree: tree.sha, parents: [parent]
});
if (ref) await api('/git/refs/heads/' + branch, 'PATCH', { sha: commit.sha, force: false });
else await api('/git/refs', 'POST', { ref: 'refs/heads/' + branch, sha: commit.sha });
console.log('Published ' + editions.map(e => e.feedFile).join(' and ') + ' at ' + release.html_url);
