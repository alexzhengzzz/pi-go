// Install into a clean checkout of the tested revision only. No database or worker changes.
import {execFileSync} from 'node:child_process';
import {readFileSync,writeFileSync,cpSync} from 'node:fs';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
const here=fileURLToPath(new URL('.',import.meta.url));
if (!process.argv[2]) throw Error('Pass a clean AIHOT checkout path');
const dir=resolve(process.argv[2]);
const git=(...args)=>execFileSync('git',args,{cwd:dir,encoding:'utf8'}).trim();
if (git('rev-parse','HEAD')!=='785c432b8247c26343935207f849ceffbf257a88' || git('status','--porcelain','--','industry','site/site.ts')) throw Error('Expected clean industry/ and site/site.ts at 785c432');
const sources=JSON.parse(readFileSync(resolve(here,'sources.json')));
// Keep discussion-only feeds out of both highlights and heat calculations.
for (const s of sources.sources) {
  if (s.participation_mode==='hot_signal') s.enabled=false;
  if (s.id==='wh-aabeta') s.enabled=true;
}
const site=resolve(dir,'site/site.ts');
const text=readFileSync(site,'utf8').replaceAll('name: "MyHOT"','name: "Window Hot"').replace('subject: "AI"','subject: "手机窗口"');
cpSync(resolve(here,'pack/industry'),resolve(dir,'industry'),{recursive:true});
writeFileSync(resolve(dir,'industry/sources.json'),JSON.stringify(sources,null,2)+'\n');
writeFileSync(site,text);
console.log('Window Hot',sources.sources.filter(s=>s.enabled).length,'enabled in seed file');
