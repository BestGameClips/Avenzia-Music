import {catalog} from '../../../../lib/store';
export const dynamic='force-dynamic';
export async function GET(req){return Response.json((await catalog()).filter(t=>t.published).map(({file,...t})=>({...t,streamURL:new URL('/api/media/'+t.id,req.url).href,cover:'/api/cover/'+t.id})))}
