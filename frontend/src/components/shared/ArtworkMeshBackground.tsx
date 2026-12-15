"use client";

import React, { useEffect, useRef } from 'react';
import { cn, getMediaUrl, getApiBaseUrl } from '@/lib/utils';
import { EXTENT, OVERSCAN, SIGMA, PAD, FRAME_MS, TEXTURE_FADE_MS, PALETTE_FADE_MS, NEUTRAL, SATURATION_MATRIX, dimensions, coverLayers, ease, blend, retainLayers, contentSquare, blurOpaque, type Weighted } from './nativeArtMeshMath';

/** Single shared port of the CURRENT Flutter BleedBackdrop / PlayerArtworkBackdropPainter.
 * The removed web spring blobs were not the painter used by the mobile PlayerShell.
 */
export type ArtworkMeshBackgroundProps = {
  coverUrl?: string | null; covers?: string[]; palette?: unknown; className?: string;
  /** True stops flow, not the cover transition. Playback surfaces pause when audio stops. */
  paused?: boolean;
};
type Texture = {kind:'art';tile:HTMLCanvasElement; matrixTile?:HTMLCanvasElement} | {kind:'palette';colors:string[]};
const neutral:Texture={kind:'palette',colors:[NEUTRAL]};
const cache=new Map<string,Texture>();
const pending=new Map<string,Promise<Texture>>();
const paletteCache=new Map<string,Texture>();
const canvas=()=>document.createElement('canvas');
function resize(c:HTMLCanvasElement,w:number,h:number){if(c.width!==w||c.height!==h){c.width=w;c.height=h;}}
function context(c:HTMLCanvasElement,read=false){return c.getContext('2d',{alpha:false,willReadFrequently:read});}
function remember<K,V>(map:Map<K,V>,key:K,value:V,max:number){map.delete(key);map.set(key,value);while(map.size>max){const first=map.keys().next();if(first.done)break;map.delete(first.value);}}
function paletteTexture(value:unknown):Texture{
  if(!Array.isArray(value))return neutral;
  const colors=value.slice(0,8).flatMap(c=>{
    if(typeof c==='string'&&/^#[0-9a-f]{6}$/i.test(c))return[c];
    if(c&&typeof c==='object'&&[c.r,c.g,c.b].every(x=>typeof x==='number'&&Number.isFinite(x)))return [`rgb(${[c.r,c.g,c.b].map(x=>Math.max(0,Math.min(255,Math.round(x)))).join(',')})`];
    return [];
  });
  if(!colors.length)return neutral;
  const key=colors.join('|');const hit=paletteCache.get(key);if(hit)return hit;
  const result:Texture={kind:'palette',colors};remember(paletteCache,key,result,32);return result;
}
function image(src:string):Promise<HTMLImageElement>{return new Promise((resolve,reject)=>{
  const img=new Image();img.crossOrigin='anonymous';img.decoding='async';
  const timeout=window.setTimeout(()=>finish(new Error('Artwork decode timeout')),5000);
  function finish(error?:Error){window.clearTimeout(timeout);img.onload=null;img.onerror=null;if(error){img.src='';reject(error);}else resolve(img);}
  img.onload=()=>finish();img.onerror=()=>finish(new Error('Artwork unavailable'));img.src=src;
});}
async function decode(src:string):Promise<Texture>{
  let img:HTMLImageElement;
  try{img=await image(src);}catch(error){
    // Reuse the existing public-image proxy only when the CDN disallows CORS.
    if(!/^https?:\/\//i.test(src)||src.includes('/proxy-image'))throw error;
    img=await image(`${getApiBaseUrl()}/utils/proxy-image?url=${encodeURIComponent(src)}`);
  }
  if(img.currentSrc.endsWith('/logo.png')&&!src.endsWith('/logo.png'))throw new Error('Fallback logo is not album artwork');
  const w=img.naturalWidth,h=img.naturalHeight;if(!w||!h)throw new Error('Empty artwork');
  let crop=contentSquare(w,h);
  if(Math.abs(w-h)>4&&w>=32&&h>=32){
    const temp=canvas();
    // Native uses the complete source pixels; cap very large photos to bound memory.
    const k=Math.min(1,2048/Math.max(w,h)),sw=Math.max(1,Math.round(w*k)),sh=Math.max(1,Math.round(h*k));
    resize(temp,sw,sh);const tc=context(temp,true);
    if(tc){tc.drawImage(img,0,0,sw,sh);const c=contentSquare(sw,sh,tc.getImageData(0,0,sw,sh).data);crop={x:c.x*w/sw,y:c.y*h/sh,side:Math.min(c.side*w/sw,c.side*h/sh)};}
    resize(temp,1,1);
  }
  const tile=canvas();resize(tile,EXTENT,EXTENT);const ctx=context(tile);if(!ctx)throw new Error('Canvas unavailable');
  ctx.imageSmoothingQuality='medium';ctx.drawImage(img,crop.x,crop.y,crop.side,crop.side,0,0,EXTENT,EXTENT);
  return {kind:'art',tile};
}
function getTexture(src:string){const hit=cache.get(src);if(hit){remember(cache,src,hit,32);return Promise.resolve(hit);}const inFlight=pending.get(src);if(inFlight)return inFlight;
  const task=decode(src).then(t=>{remember(cache,src,t,32);return t;}).finally(()=>pending.delete(src));pending.set(src,task);return task;
}
function hasFilter(ctx:CanvasRenderingContext2D){if(!('filter' in ctx))return false;ctx.filter='blur(1px)';const yes=ctx.filter==='blur(1px)';ctx.filter='none';return yes;}
function matrixTile(texture:Extract<Texture,{kind:'art'}>){
  if(texture.matrixTile)return texture.matrixTile;
  const out=canvas();resize(out,EXTENT,EXTENT);const ctx=context(out,true)!;ctx.drawImage(texture.tile,0,0);
  const img=ctx.getImageData(0,0,EXTENT,EXTENT),a=img.data,m=SATURATION_MATRIX;
  for(let i=0;i<a.length;i+=4){const r=a[i],g=a[i+1],b=a[i+2];a[i]=m[0]*r+m[1]*g+m[2]*b;a[i+1]=m[3]*r+m[4]*g+m[5]*b;a[i+2]=m[6]*r+m[7]*g+m[8]*b;}
  ctx.putImageData(img,0,0);return texture.matrixTile=out;
}
function paint(ctx:CanvasRenderingContext2D,texture:Texture,w:number,h:number,elapsed:number,filter:boolean){
  if(texture.kind==='palette'){
    const colors=texture.colors;if(colors.length===1)ctx.fillStyle=colors[0];else{const g=ctx.createLinearGradient(0,0,w,h);colors.forEach((c,i)=>g.addColorStop(i/(colors.length-1),c));ctx.fillStyle=g;}ctx.fillRect(0,0,w,h);return;
  }
  ctx.fillStyle='#000';ctx.fillRect(0,0,w,h);
  const {side,layers}=coverLayers(w,h,elapsed);const tile=filter?texture.tile:matrixTile(texture);
  for(const l of layers){ctx.save();ctx.translate(w/2,h/2);ctx.rotate(l.orbit);ctx.translate(l.x,l.y);ctx.rotate(l.rotation);if(filter)ctx.filter='saturate(2.5)';ctx.imageSmoothingQuality='medium';ctx.drawImage(tile,-side/2,-side/2,side,side);ctx.restore();}
  ctx.fillStyle='rgba(0,0,0,0.30196078431372547)';ctx.fillRect(0,0,w,h);
  ctx.fillStyle='rgba(255,255,255,0.10196078431372549)';ctx.fillRect(0,0,w,h);
}
export const ArtworkMeshBackground=React.memo(function ArtworkMeshBackground({coverUrl,covers,palette,className,paused=false}:ArtworkMeshBackgroundProps){
  const host=useRef<HTMLDivElement>(null),output=useRef<HTMLCanvasElement>(null);
  const apply=useRef<(t:Texture)=>void>(()=>{}),syncRef=useRef<()=>void>(()=>{});
  const pausedRef=useRef(paused);pausedRef.current=paused;
  const src=getMediaUrl(coverUrl||covers?.[0],'image')||'';
  const fallback=paletteTexture(palette);
  // Cache is shared across desktop, mobile, sidebar and release pages.
  useEffect(()=>{
    const wrap=host.current,out=output.current;if(!wrap||!out)return;
    const scene=canvas(),layer=canvas(),padded=canvas();
    const ctx=context(out),lc=context(layer),pc=context(padded);
    if(!ctx||!lc||!pc)return;
    const filter=hasFilter(ctx)&&hasFilter(lc);
    const sc=context(scene,!filter);if(!sc)return;
    let from:Weighted<Texture>[]=[],target:Texture=cache.get(src)||fallback,progress=1,fadeMs=TEXTURE_FADE_MS,elapsed=0;
    let w=8,h=8,raf=0,timer=0,lastMotion=0,lastFade=0,visible=true,disposed=false,overscanned=false;
    const reduced=window.matchMedia('(prefers-reduced-motion: reduce)');
    const shown=()=>blend(from,target,ease(progress));
    function draw(){
      // Flutter paints the neutral/palette fallback directly, without overscan or blur.
      const layers=shown();
      if(layers.length===1&&layers[0].texture.kind==='palette'){
        if(overscanned){out!.style.inset='0';out!.style.width='100%';out!.style.height='100%';overscanned=false;}paint(ctx!,layers[0].texture,w,h,elapsed,filter);return;
      }
      if(!overscanned){out!.style.inset='-15%';out!.style.width='130%';out!.style.height='130%';overscanned=true;}
      let total=0;
      for(const item of layers){paint(lc!,item.texture,w,h,elapsed,filter);total+=item.weight;sc!.globalAlpha=item.weight/total;sc!.drawImage(layer,0,0);}
      sc!.globalAlpha=1;
      if(!filter){const pixels=sc!.getImageData(0,0,w,h);blurOpaque(pixels.data,w,h);ctx!.putImageData(pixels,0,0);return;}
      // Edge replication implements Flutter TileMode.clamp, avoiding dark borders.
      pc!.drawImage(scene,PAD,PAD);pc!.drawImage(scene,0,0,w,1,PAD,0,w,PAD);pc!.drawImage(scene,0,h-1,w,1,PAD,PAD+h,w,PAD);
      pc!.drawImage(scene,0,0,1,h,0,PAD,PAD,h);pc!.drawImage(scene,w-1,0,1,h,PAD+w,PAD,PAD,h);
      for(const [sx,sy,dx,dy] of [[0,0,0,0],[w-1,0,PAD+w,0],[0,h-1,0,PAD+h],[w-1,h-1,PAD+w,PAD+h]])pc!.drawImage(scene,sx,sy,1,1,dx,dy,PAD,PAD);
      ctx!.filter=`blur(${SIGMA}px)`;ctx!.drawImage(padded,-PAD,-PAD);ctx!.filter='none';
    }
    function size(){const d=dimensions(wrap!.clientWidth,wrap!.clientHeight);w=d.w;h=d.h;for(const c of [out!,scene,layer])resize(c,w,h);resize(padded,w+2*PAD,h+2*PAD);draw();}
    function stop(){window.clearTimeout(timer);if(raf)cancelAnimationFrame(raf);raf=0;lastMotion=0;lastFade=0;}
    const canRun=()=>!disposed&&!document.hidden&&visible&&!reduced.matches&&(progress<1||(!pausedRef.current&&target.kind==='art'));
    function tick(now:number){
      raf=0;if(!canRun()){lastMotion=lastFade=0;return;}
      if(!lastMotion)lastMotion=now;if(!lastFade)lastFade=now;
      let repaint=false;
      const dt=now-lastMotion;
      // Keep cover transitions fluid, then sleep between slow background updates.
      if(dt>=FRAME_MS){lastMotion=now;if(!pausedRef.current){elapsed+=Math.min(dt,100)/1000;repaint=true;}}
      if(progress<1){progress=Math.min(1,progress+(now-lastFade)/fadeMs);if(progress===1)from=[];repaint=true;}
      lastFade=now;
      if(repaint)draw();
      if(!canRun())return;
      if(progress<1)raf=requestAnimationFrame(tick);
      else timer=window.setTimeout(()=>{if(canRun())raf=requestAnimationFrame(tick);},FRAME_MS);
    }
    function sync(){stop();if(reduced.matches||document.hidden||!visible){if(progress<1){progress=1;from=[];draw();}return;}if(canRun())raf=requestAnimationFrame(tick);}
    apply.current=t=>{if(target===t)return;from=retainLayers(shown(),target);target=t;progress=reduced.matches?1:0;fadeMs=t.kind==='art'?TEXTURE_FADE_MS:PALETTE_FADE_MS;if(progress===1)from=[];draw();sync();};syncRef.current=sync;
    const ro=new ResizeObserver(size);ro.observe(wrap);const io=new IntersectionObserver(([e])=>{visible=e?.isIntersecting??true;sync();});io.observe(wrap);
    document.addEventListener('visibilitychange',sync);window.addEventListener('pagehide',stop);window.addEventListener('pageshow',sync);reduced.addEventListener('change',sync);size();sync();
    return()=>{disposed=true;stop();ro.disconnect();io.disconnect();document.removeEventListener('visibilitychange',sync);window.removeEventListener('pagehide',stop);window.removeEventListener('pageshow',sync);reduced.removeEventListener('change',sync);apply.current=()=>{};syncRef.current=()=>{};};
  },[]);
  const fallbackRef=useRef(fallback);fallbackRef.current=fallback;
  const failedSource=useRef<string|null>(null);
  useEffect(()=>{let stale=false;failedSource.current=null;if(!src){apply.current(fallbackRef.current);return;}
    const cached=cache.get(src);if(cached)apply.current(cached);else getTexture(src).then(t=>{if(!stale)apply.current(t);}).catch(()=>{if(!stale){failedSource.current=src;apply.current(fallbackRef.current);}});return()=>{stale=true;};
  },[src]);
  useEffect(()=>{if(!src||failedSource.current===src)apply.current(fallback);},[fallback,src]);
  useEffect(()=>syncRef.current(),[paused]);
  return <div ref={host} aria-hidden="true" className={cn('absolute inset-0 overflow-hidden pointer-events-none select-none',className)} style={{background:NEUTRAL,contain:'layout paint style'}}><canvas ref={output} style={{position:'absolute',inset:0,width:'100%',height:'100%',display:'block'}}/></div>;
});
