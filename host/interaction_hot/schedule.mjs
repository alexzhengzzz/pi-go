import { desktopHosts, localRequest } from '../bridge/local-ipc.mjs';
import { fileURLToPath } from 'node:url';
const cwd=fileURLToPath(new URL('../../',import.meta.url)).replace(/\/$/,'');
const sockets=await desktopHosts();
if(sockets.length!==1) throw Error('Expected one Pi-Go host');
async function post(route,data) {
  const result=await localRequest(sockets[0],'POST','/schedules/'+route,data);
  if(result.status!==200) throw Error(JSON.stringify(result.data));
  return result.data;
}
const name='Interaction Hot 每日早报';
const state=await post('sync',{paths:[cwd],includeJobs:true});
const existing=state.jobs.find(j=>j.name===name);
const job=existing ?? (await post('update',{cwd,name,operation:'create',agent:'codex',kind:'daily',time:'08:00',catchUp:240,
  requestId:'32739490-ea65-4c7b-b6cb-d394c3d967cd',
  prompt:'生成 Interaction Hot 每日早报。请读取并遵循 docs/interaction-hot/editor.md。先检查 ~/.local/share/interaction-hot/ 下最近已到北京时间 08:00 的日期对应的 YYYY-MM-DD.md。如已存在直接原样返回早报正文，否则按该文件流程采集、核验、出稿。只返回早报。'})).job;
console.log(name,job.id,job.enabled,job.time,new Date(job.nextAt).toISOString(),state.timezone);
if(process.argv.includes('--test')) console.log(await post('update',{cwd,operation:'run',id:job.id,version:job.version,scheduleVersion:job.version,requestId:'ih-first-20261220'}));
