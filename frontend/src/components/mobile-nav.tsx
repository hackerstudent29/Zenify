"use client";
import React, { useEffect, useLayoutEffect, useRef, useState, useId } from "react";
import { usePathname, useRouter } from "next/navigation";
import { animate, motion, useMotionValue, useReducedMotion, useTransform, useVelocity } from "framer-motion";
// Native painter coordinates, copied from apple_glass.dart and reference_music_dock.dart.
function Glyph({kind,size}:{kind:number;size:number}) { const mask=useId(); return <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
{kind===0?<path fillRule="evenodd" d="M3.07 12Q3.07 11.73 3.5 11.35L11.45 4.82Q12 4.37 12.55 4.82L20.5 11.35Q20.93 11.73 20.93 12V21.65Q20.93 22.8 19.78 22.8H4.22Q3.07 22.8 3.07 21.65ZM9.33 22.8V16.27Q9.33 15.87 9.73 15.87H14.28Q14.68 15.87 14.68 16.27V22.8Z"/>:kind===1?<>{[3.8,12.7].flatMap(x=>[5.15,14.1].map(y=><rect key={`${x}-${y}`} x={x} y={y} width="7.5" height="7.5" rx="1.67"/>))}</>:kind===2?<><circle cx="12" cy="13.149" r="1.577"/>{[4.204,7.399,10.662].flatMap(r=>[0,Math.PI].map(a=>{const h=45.7*Math.PI/180;return <path key={`${r}-${a}`} d={`M${12+r*Math.cos(a-h)} ${13.149+r*Math.sin(a-h)} A${r} ${r} 0 0 1 ${12+r*Math.cos(a+h)} ${13.149+r*Math.sin(a+h)}`} stroke="currentColor" strokeWidth="1.618" strokeLinecap="round" fill="none"/>}))}</>:kind===3?<><defs><mask id={mask}><rect width="24" height="24" fill="white"/><g fill="black"><path d="M9.87 11.35L14.82 9.85V12.2L14.08 12.46L10.58 13.62Z"/><rect x="9.87" y="11.35" width=".71" height="6.44"/><rect x="14.08" y="10.2" width=".74" height="6.19"/><ellipse cx="9.21" cy="18.05" rx="1.45" ry="1.1" transform="rotate(-30 9.21 18.05)"/><ellipse cx="13.45" cy="16.65" rx="1.45" ry="1.1" transform="rotate(-30 13.45 16.65)"/></g></mask></defs><rect x="8.17" y="2" width="7.64" height="1.08" rx=".8"/><rect x="6.43" y="4.24" width="11.14" height="1.39" rx="1"/><rect x="4.54" y="6.91" width="14.92" height="15.09" rx="2.55" mask={`url(#${mask})`}/></>:<><circle cx="10.454" cy="11.547" r="6.019" fill="none" stroke="currentColor" strokeWidth="1.555"/><path d="M15.118 16.212L19.242 20.336" stroke="currentColor" strokeWidth="2.319" strokeLinecap="round"/></>}
</svg> }

import { glassSurface } from "@/components/mobile/glass";
import { chromeMetrics, mobileSheetProgress, clamp } from "@/components/mobile/NativeMobileGeometry";
import { dockHide } from "@/components/mobile/NativePlayerMotion";
import { useUIStore } from "@/store/ui";
const items = [{label:"Home",href:"/"},{label:"New",href:"/new"},{label:"Radio",href:"/radio"},{label:"History",href:"/history"},{label:"Search",href:"/search"}];
const spring = {type:"spring",mass:1,stiffness:380,damping:30} as const;
export function MobileNav(){
 const path=usePathname()||"/",router=useRouter(),osReduce=useReducedMotion();
 const appReduce=useUIStore(s=>s.reducedMotion),reduce=!!osReduce||appReduce;
 const active=path==="/"?0:/^\/(new|explore)(\/|$)/.test(path)?1:/^\/radio(\/|$)/.test(path)?2:/^\/(playlist|history)(\/|$)/.test(path)?3:/^\/(search|discover)(\/|$)/.test(path)?4:0;
 const [w,setW]=useState(390),[hover,setHover]=useState<number|null>(null),[rowW,setRowW]=useState(0);
 const row=useRef<HTMLDivElement>(null),drag=useRef<{id:number;x:number;time:number;v:number;start:number;last:number}|null>(null),anim=useRef<{stop:()=>void}|null>(null);
 const pos=useMotionValue(active),lift=useMotionValue(0),velocity=useVelocity(pos);
 const cm=chromeMetrics(w),slot=rowW/5;
 const slotMV=useMotionValue(slot),rowMV=useMotionValue(rowW),heightMV=useMotionValue(cm.dock);
 useLayoutEffect(()=>{slotMV.set(slot);rowMV.set(rowW);heightMV.set(cm.dock)},[slot,rowW,cm.dock]);
 const lensW=useTransform([velocity,lift,slotMV],([v,l,s]:number[])=>Math.max(0,(s-4)*(1+(reduce?0:Math.min(Math.abs(v)/16,.14))+.04*l)));
 const lensH=useTransform([velocity,lift,heightMV],([v,l,h]:number[])=>Math.max(0,(h-8)*(1-(reduce?0:Math.min(Math.abs(v)/16,.14))*.35+.06*l)));
 const left=useTransform([pos,lensW,slotMV,rowMV],([p,width,s,r]:number[])=>clamp((p+.5)*s-width/2,2,Math.max(2,r-width-2)));
 const lensX=useTransform([left,lensW,slotMV],([l,w,s]:number[])=>l+(w-Math.max(1,s-4))/2);
 const lensScaleX=useTransform([lensW,slotMV],([w,s]:number[])=>w/Math.max(1,s-4));
 const lensScaleY=useTransform([lensH,heightMV],([h,d]:number[])=>h/Math.max(1,d-8));
 const opacity=useTransform(mobileSheetProgress,p=>1-dockHide(p));
 const visibility=useTransform(opacity,o=>o>0?"visible":"hidden");
 const y=useTransform(opacity,o=>90*(1-o));
 const pe=useTransform(opacity,o=>o<.5?"none":"auto");
 function settle(i:number,v=0){anim.current?.stop();if(reduce)pos.set(i);else anim.current=animate(pos,i,{...spring,velocity:v});}
 useEffect(()=>{if(!drag.current){settle(active);setHover(null)}},[active,reduce]);
 useLayoutEffect(()=>{const update=()=>{setW(window.innerWidth);setRowW(row.current?.clientWidth||0)};update();const ro=new ResizeObserver(update);if(row.current)ro.observe(row.current);window.addEventListener("resize",update);return()=>{ro.disconnect();window.removeEventListener("resize",update);anim.current?.stop()}},[]);
 function locate(x:number){return clamp((x-(row.current?.getBoundingClientRect().left||0))/Math.max(1,slot)-.5,0,4)}
 function select(i:number){setHover(i);settle(i);if(i!==active||path!==items[i].href)router.push(items[i].href);else setHover(null)}
 return <motion.nav aria-label="Primary navigation" style={{marginInline:cm.side,paddingBottom:"calc(5px + env(safe-area-inset-bottom,0px))",opacity,y,visibility:visibility as any,pointerEvents:pe as any}} className="relative select-none zen-native-dock">
 <div ref={row} className="relative flex rounded-full touch-none" style={{...glassSurface,height:cm.dock,background:"linear-gradient(180deg,rgba(255,255,255,.08),transparent),rgba(51,51,51,.16)",border:".65px solid #d9d9d930",boxShadow:"0 14px 36px #00000073,inset 0 1px 0 #ffffff38"}}
 onPointerDown={e=>{if(e.button!==0||!slot)return;anim.current?.stop();drag.current={id:e.pointerId,x:e.clientX,time:performance.now(),v:0,start:e.clientX,last:Math.round(locate(e.clientX))};e.currentTarget.setPointerCapture(e.pointerId);setHover(drag.current.last);animate(lift,1,{duration:reduce?0:.16});}}
 onPointerMove={e=>{const d=drag.current;if(!d||d.id!==e.pointerId)return;const now=performance.now();d.v=(e.clientX-d.x)/Math.max(1,now-d.time)*1000;d.x=e.clientX;d.time=now;const p=locate(e.clientX);if(Math.abs(e.clientX-d.start)>4){pos.set(p);const i=Math.round(p);if(i!==d.last){d.last=i;setHover(i);navigator.vibrate?.(4)}}}}
 onPointerUp={e=>{const d=drag.current;if(!d||d.id!==e.pointerId)return;drag.current=null;animate(lift,0,{duration:reduce?0:.16});const v=performance.now()-d.time>100?0:clamp(d.v/Math.max(1,slot),-12,12);const i=Math.round(clamp(locate(e.clientX)+(Math.abs(e.clientX-d.start)>4?v*.06:0),0,4));setHover(i);settle(i,v);if(path!==items[i].href)router.push(items[i].href);if(i===active)setHover(null)}}
 onPointerCancel={()=>{drag.current=null;setHover(null);animate(lift,0,{duration:.16});settle(active)}}>
 {rowW>0&&<motion.div className="absolute rounded-full pointer-events-none" style={{left:0,top:4,width:Math.max(1,slot-4),height:Math.max(1,cm.dock-8),x:lensX,scaleX:lensScaleX,scaleY:lensScaleY,background:"linear-gradient(#b8b8be36,#78788022)",border:".65px solid #ffffff34"}}/>}
 {items.map(({label,href},i)=>{const selected=(hover??active)===i;return <motion.button key={href} type="button" aria-current={active===i?"page":undefined} aria-label={label} onClick={e=>{if(e.detail===0)select(i)}} whileTap={reduce?undefined:{scale:.9}} animate={{scale:selected?1.04:1}} transition={{duration:reduce?0:.19}} className="relative z-10 flex flex-1 min-w-0 flex-col items-center justify-center outline-none" style={{color:selected?"var(--brand, #fa2d55)":"rgba(255,255,255,.85)",gap:clamp(cm.dock*.045,2,3),fontFamily:"var(--font-ui)",WebkitTapHighlightColor:"transparent"}}><Glyph kind={i} size={i===3?clamp(cm.dock*.58,28,34):clamp(cm.dock*.56,26,32)}/><span style={{fontSize:11,fontWeight:selected?600:500,letterSpacing:.06,lineHeight:1.1}}>{label}</span></motion.button>})}
 </div></motion.nav>
}
