import axios from 'axios';
const HOUR=60*60*1000;
export interface AppleArtistProfile {
  url: string | null;
  imageUrl: string | null;
  bannerUrl: string | null;
  bio: string | null;
}
const EMPTY_PROFILE: AppleArtistProfile = { url: null, imageUrl: null, bannerUrl: null, bio: null };
const cache=new Map<string,{data:AppleArtistProfile,expires:number}>();
const waiting: Array<() => void> = [];
let active = 0;
const pending=new Map<string,Promise<AppleArtistProfile>>();
export const artistIdentity=(value:string)=>value.normalize('NFKC').trim().toLocaleLowerCase().replace(/\s+/g,' ');
export function extractArtistMotionUrl(html:string):string|null {
  const text=html.replace(/\\u002[fF]/g,'/').replace(/\\\//g,'/').replace(/&amp;/g,'&');
  // Extract only a value belonging to a recognised artist editorial field.
  // A balanced JSON object prevents a later album clip from being mistaken for it.
  for(const key of ['motionArtistWide16x9','motionArtistWide','motionArtistFullscreen','artistMotionWide16x9','artistMotionVideo','artistMotion','motionDetailWide16x9','motionDetailWide','editorialVideo','motionArtistTall','motionArtistSquare','motionDetailTall','motionDetailSquare']) {
    const marker=new RegExp('"'+key+'"\\s*:\\s*','gi');
    for(const match of text.matchAll(marker)) {
      const start=match.index!+match[0].length;
      const first=text[start]; let end=start;
      if(first==='{') {
        let depth=0, quoted=false, escape=false;
        for(;end<Math.min(text.length,start+24000);end++) {
          const c=text[end];
          if(quoted){if(escape)escape=false;else if(c==='\\')escape=true;else if(c==='"')quoted=false;continue;}
          if(c==='"'){quoted=true;continue;}
          if(c==='{')depth++;
          if(c==='}'&&--depth===0){end++;break;}
        }
        if(depth!==0)continue;
      } else if(first==='"') {end=text.indexOf('"',start+1)+1;if(end<=start)continue;}
      else continue;
      const region=text.slice(start,end);
      const url=region.match(/https:\/\/mvod\.itunes\.apple\.com\/[A-Za-z0-9_./%~-]+\.m3u8(?:\?[^"\s<>\\]*)?/i)?.[0];
      if(url){try{const parsed=new URL(url);if(parsed.hostname==='mvod.itunes.apple.com'&&parsed.protocol==='https:'&&parsed.pathname.endsWith('.m3u8'))return parsed.href;}catch{}}
    }
  }
  return null;
}

export function extractAppleArtistMetadata(html: string): Omit<AppleArtistProfile, 'url'> {
  let imageUrl: string | null = null;
  let bannerUrl: string | null = null;
  let bio: string | null = null;

  try {
    const match = html.match(/<script[^>]*id="serialized-server-data"[^>]*>([\s\S]*?)<\/script>/i);
    if (match?.[1]) {
      const jsonText = match[1];
      const parsed = JSON.parse(jsonText);
      const findBio = (node: any, depth = 0): string | null => {
        if (!node || typeof node !== 'object' || depth > 12) return null;
        if (typeof node.bio === 'string' && node.bio.trim().length > 20) return node.bio.trim();
        if (Array.isArray(node)) {
          for (const item of node) {
            const found = findBio(item, depth + 1);
            if (found) return found;
          }
        } else {
          for (const v of Object.values(node)) {
            const found = findBio(v, depth + 1);
            if (found) return found;
          }
        }
        return null;
      };
      bio = findBio(parsed);
    }
  } catch {}

  // Page-level artwork belongs to the artist. The first serialized artwork may be an album.
  const tag = html.match(/<meta\b[^>]*\bproperty=["']og:image["'][^>]*>/i)?.[0];
  const src = tag?.match(/\bcontent=["']([^"']+)["']/i)?.[1];
  if (src && /^https:\/\/is\d+-ssl\.mzstatic\.com\/image\/thumb\/(?:AMCArtistImages|Features|Music)[^/]*\/.+\/\d+x\d+[^/]*$/i.test(src)) {
    imageUrl = src.replace(/\/\d+x\d+[^/]*$/, '/1000x1000cc.jpg');
    bannerUrl = src.replace(/\/\d+x\d+[^/]*$/, '/1920x1080cc.jpg');
  }

  return { imageUrl, bannerUrl, bio };
}

export async function resolveArtistAppleProfile(name: string): Promise<AppleArtistProfile> {
  const key=artistIdentity(name);if(!key||key.length>160)return EMPTY_PROFILE;
  const hit=cache.get(key);if(hit&&hit.expires>Date.now())return hit.data;
  const inflight=pending.get(key);if(inflight)return inflight;
  if(pending.size>=60)return EMPTY_PROFILE;
  const job=(async()=>{
    // Bound concurrent Apple requests while a grid of artists loads.
    if (active >= 8) await new Promise<void>(resume => waiting.push(resume));
    else active++;
    let data: AppleArtistProfile = { ...EMPTY_PROFILE };
    try{
      const search=await axios.get('https://itunes.apple.com/search',{params:{term:name,entity:'musicArtist',limit:5,country:'IN'},timeout:3000,maxRedirects:0,maxContentLength:256*1024});
      const results=Array.isArray(search.data?.results)?search.data.results:[];
      const candidates = results.filter((r:any)=>typeof r.artistName==='string' && /^\d+$/.test(String(r.artistId)));
      const compact = (v:string) => artistIdentity(v).replace(/[.\s]+/g, '');
      const exact = candidates.find((r:any)=>artistIdentity(r.artistName)===key);
      const similar = candidates.filter((r:any)=>compact(r.artistName)===compact(key));
      const match = exact || (similar.length===1 ? similar[0] : null);
      if(match){
        const slug=String(match.artistName).normalize('NFKD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'') || 'artist';
        let pageUrl=`https://music.apple.com/in/artist/${slug}/${String(match.artistId)}`;
        try { const link=new URL(match.artistLinkUrl); if(['music.apple.com','itunes.apple.com'].includes(link.hostname) && link.protocol==='https:' && /\/artist\//.test(link.pathname) && link.pathname.endsWith('/'+String(match.artistId))) pageUrl=`https://music.apple.com${link.pathname}`; } catch {}
        const page=await axios.get(pageUrl,{timeout:4500,maxRedirects:0,maxContentLength:3*1024*1024,responseType:'text',headers:{Accept:'text/html','User-Agent':'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36'}});
        if(typeof page.data==='string'){
          const meta = extractAppleArtistMetadata(page.data);
          data = {
            url: extractArtistMotionUrl(page.data),
            imageUrl: meta.imageUrl,
            bannerUrl: meta.bannerUrl,
            bio: meta.bio,
          };
        }
      }
    }catch{/* provider unavailable: fall back */}
    finally {
      const next = waiting.shift();
      if (next) next(); else active--;
    }
    const hasUseful = !!(data.url || data.imageUrl || data.bannerUrl || data.bio);
    cache.set(key,{data,expires:Date.now()+(hasUseful?HOUR:5*60*1000)});
    if(cache.size>256)cache.delete(cache.keys().next().value!);
    return data;
  })();
  pending.set(key,job);try{return await job;}finally{pending.delete(key);}
}

export async function resolveArtistMotionHero(name:string):Promise<string|null>{
  const profile = await resolveArtistAppleProfile(name);
  return profile.url;
}
