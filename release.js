'use strict';
const https = require('node:https');
const REPO = 'dimabytska-del/Mi-wach';
const RELEASES = 'https://github.com/' + REPO + '/releases';
function version(value) {
  const match = /^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/.exec(value || '');
  return match && match.slice(1).map(Number);
}
function newer(candidate, current) {
  const a = version(candidate), b = version(current);
  if (!a || !b || [...a, ...b].some(n => !Number.isSafeInteger(n))) return false;
  for (let i=0; i<3; i++) if (a[i] !== b[i]) return a[i] > b[i];
  return false;
}
function findUpdate(release, current) {
  if (!release || release.draft || release.prerelease || !newer(release.tag_name, current)) return null;
  const tag = release.tag_name;
  const expected = RELEASES + '/tag/' + tag;
  if (release.html_url !== expected || !Array.isArray(release.assets) ||
      !release.assets.some(a => a && a.state === 'uploaded' && /\.exe$/i.test(a.name || ''))) return null;
  return {version: tag.replace(/^v/, ''), url: expected};
}
function fetchLatest() {
  return new Promise((resolve, reject) => {
    const req = https.get('https://api.github.com/repos/' + REPO + '/releases/latest', {
      headers: {'User-Agent':'My-Watch-Update', Accept:'application/vnd.github+json'}
    }, res => {
      if (res.statusCode === 404) { res.resume(); resolve(null); return; }
      if (res.statusCode !== 200) { res.resume(); reject(new Error('GitHub HTTP ' + res.statusCode)); return; }
      const chunks = [];
      let size = 0;
      res.on('data', chunk => {
        size += chunk.length;
        if (size > 2 * 1024 * 1024) req.destroy(new Error('Завелика відповідь GitHub.'));
        else chunks.push(chunk);
      });
      res.on('error', reject);
      res.on('end', () => {
        try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8'))); }
        catch (err) { reject(err); }
      });
    });
    req.on('error', reject);
    const deadline = setTimeout(() => req.destroy(new Error('GitHub не відповідає.')), 15000);
    req.on('close', () => clearTimeout(deadline));
  });
}
module.exports = { newer, findUpdate, fetchLatest };
