/** Portrait PlayerShell motion port from mobile/lib/views/player/player_shell.dart.
 * Progress is normalized (0 = mini, 1 = full); positive velocity opens.
 * Geometry is in CSS pixels, matching Flutter logical pixels. No DOM reads per frame.
 */
export const clamp01 = (v:number) => Math.max(0, Math.min(1, v));
export const mix = (a:number,b:number,t:number) => a+(b-a)*t;
export function smooth01(x:number) { const t=clamp01(x); return t*t*(3-2*t); }
export const sheetTravel = (h:number) => Math.max(1,h*.70);
export const sheetAlpha = (p:number) => clamp01((p-.20)/.75)**2;
export const bodyAlpha = (p:number) => smooth01((p-.70)/.30);
export const miniAlpha = (p:number) => 1-smooth01(p/.14);
export const SPRINGS = {
  tap: {mass:0.8,stiffness:460,damping:34},
  open: {mass:0.8,stiffness:500,damping:36},
  close: {mass:0.8,stiffness:440,damping:35},
  dock: {mass:0.85,stiffness:420,damping:36},
  pause: {mass:.6,stiffness:300,damping:22},
  horizontal: {mass:1,stiffness:240,damping:28},
  press: {mass:1,stiffness:700,damping:40},
  release: {mass:1,stiffness:420,damping:15},
} as const;
export function dragProgress(base:number,dy:number,travel:number){return clamp01(base-dy/Math.max(1,travel));}
export function releaseTarget(startedClosed:boolean,p:number,vy:number,travel:number,dy=0):0|1 {
  const vt=-vy/Math.max(1,travel);
  return startedClosed
    ? (vy < -40 || vt > .06 || p > .15 || dy < -18 ? 1:0)
    : (vy < -120 || vt > .12 || (p > .72 && vy < 900) ? 1:0);
}
export type ArtRect={left:number;top:number;size:number};
export function flyingArt(mini:ArtRect,big:ArtRect,head:ArtRect,p:number,d:number,pause:number,dx:number){
  p=clamp01(p); d=clamp01(d);
  const target={left:mix(big.left,head.left,d),top:mix(big.top,head.top,d),size:mix(big.size,head.size,d)};
  const px=1-(1-p)**2, sp=(p+px)/2;
  const cx=mix(mini.left+mini.size/2,target.left+target.size/2,px)+dx*p*(1-d);
  const cy=mix(mini.top+mini.size/2,target.top+target.size/2,p);
  const size=mix(mini.size,target.size,sp)*(1-(1-pause)*(1-d)*p);
  return {left:cx-size/2,top:cy-size/2,size,radius:mix(6,mix(12,7,d),p)};
}
/** Flutter Curves.easeOut = cubic(0,0,.58,1); invert its x coordinate. */
export function dockHide(p:number){const x=clamp01(p/.2);let lo=0,hi=1;for(let i=0;i<12;i++){const t=(lo+hi)/2;const bx=3*(1-t)*t*t*.58+t*t*t;if(bx<x)lo=t;else hi=t;}const t=(lo+hi)/2;return x===0?0:x===1?1:3*(1-t)*t*t+t*t*t;}
