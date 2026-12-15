import fs from 'node:fs/promises';import path from 'node:path';import crypto from 'node:crypto';
export const root=path.resolve(process.env.DATA_DIR||'data');
export async function init(){await fs.mkdir(root,{recursive:true});}
export async function catalog(){await init();try{return JSON.parse(await fs.readFile(path.join(root,'catalog.json'),'utf8'))}catch(e){if(e.code==='ENOENT')return [];throw e}}
let chain=Promise.resolve();
export function mutate(fn){const task=chain.then(async()=>{let rows=await catalog();let result=await fn(rows);let tmp=path.join(root,'catalog.tmp');await fs.writeFile(tmp,JSON.stringify(rows));await fs.rename(tmp,path.join(root,'catalog.json'));return result});chain=task.catch(()=>{});return task}
export function authorized(req){const secret=process.env.ADMIN_TOKEN;if(!secret)return false;const a=Buffer.from(req.headers.get('authorization')||'');const b=Buffer.from('Bearer '+secret);return a.length===b.length&&crypto.timingSafeEqual(a,b)}
export const idOK=id=>/^[a-f0-9-]{36}$/.test(id);
