// Run from this folder with the path to a dependency-installed AIHOT checkout.
// previewSource reads the migrated database. No collection, scoring or notifications.
import fs from 'node:fs';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {setTimeout as wait} from 'node:timers/promises';
if (!process.argv[2] || !process.env.DATABASE_URL) throw Error('Set DATABASE_URL and pass the AIHOT root as argument 1');
const root = resolve(process.argv[2],'packages/backend/src');
const {previewSource} = await import(pathToFileURL(resolve(root,'admin/sources.ts')));
const {closeDb} = await import(pathToFileURL(resolve(root,'db.ts')));
const {assertSupportedConfig} = await import(pathToFileURL(resolve(root,'sources/config-keys.ts')));
const {sources} = JSON.parse(fs.readFileSync(new URL(process.argv.includes('--lite')?'./sources-lite.json':'./sources.json', import.meta.url)));
const ids = new Set(), urls = new Set(), queue = [];
for (const s of sources) {
  assertSupportedConfig(s.kind,s.config);
  const url = s.config.url ?? s.config.feedUrl;
  if (!['web_list','rss','json_list'].includes(s.kind) || !url.startsWith('https://') || ids.has(s.id) || urls.has(url)) throw Error(s.id);
  ids.add(s.id); urls.add(url);
  if ((!s.enabled && !process.argv.includes('--all')) || (process.argv.includes('--skip-github') && new URL(url).hostname==='api.github.com')) continue;
  queue.push(s);
}
console.error('Validated', ids.size, 'configs. Previewing', queue.length);
const throttle = new Map(), limited = new Set();
async function worker() {
  while(queue.length) {
    const source = queue.shift();
    const host = new URL(source.config.url ?? source.config.feedUrl).hostname;
    const next = Math.max(Date.now(),throttle.get(host) ?? 0);
    throttle.set(host,next+1200);
    await wait(Math.max(1,next-Date.now()));
    const record = {id:source.id,checkedAt:new Date().toISOString()};
    if (limited.has(host)) {
      console.log(JSON.stringify({...record,skipped:'Earlier request hit rate or access limit'}));
      continue;
    }
    try {
      const p = await previewSource({...source,uses:[]});
      const valid = p.items.filter(x=>x.publishedAt && x.title.trim() && /^https?:\/\//.test(x.url) && Date.parse(x.publishedAt)<=Date.now()+300000);
      record.total=p.count;
      record.validInFirst20=valid.length;
      record.latest=valid.sort((a,b)=>b.publishedAt.localeCompare(a.publishedAt))[0]?.publishedAt;
      record.sample=valid[0]?.url;
      if (!valid.length) throw Error('No usable dated entries');
    } catch(e) {
      record.error=e.message.slice(0,180);
      if (/HTTP (429|403)/.test(record.error)) limited.add(host);
      process.exitCode=1;
    }
    console.log(JSON.stringify(record));
  }
}
try { await Promise.all(Array.from({length:5},worker)); } finally {await closeDb();}
