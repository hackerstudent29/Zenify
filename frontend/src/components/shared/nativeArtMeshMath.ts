/** Literal constants and geometry from mobile/lib/views/player/{player_artwork_backdrop,bleed_artwork}.dart. */
export const EXTENT = 96;
export const OVERSCAN = 1.3;
export const PIXEL_SIZE = 8;
export const SIGMA = 8.5;
export const PAD = Math.ceil(SIGMA * 3);
export const FRAME_MS = 80; // Slow 70-120 second orbits need only about 11 updates/s.
export const TEXTURE_FADE_MS = 720;
export const PALETTE_FADE_MS = 420;
export const NEUTRAL = '#424242';
export const SATURATION_MATRIX = [2.1805,-1.0725,-.108,-.3195,1.4275,-.108,-.3195,-1.0725,2.392] as const;
export function dimensions(width:number,height:number) {
  return {w:Math.max(8,Math.round(width*OVERSCAN/PIXEL_SIZE)),h:Math.max(8,Math.round(height*OVERSCAN/PIXEL_SIZE))};
}
export function coverLayers(w:number,h:number,elapsed:number) {
  const turn=(p:number)=>(elapsed%p)/p*2*Math.PI;
  const orbit=turn(70);
  return {side:Math.round(Math.max(w,h)*OVERSCAN),layers:[{x:0,y:0,rotation:-turn(120),orbit:0},{x:-.95*w,y:-.7*h,rotation:turn(90),orbit:0},{x:-.5*w,y:.7*h,rotation:orbit,orbit}]};
}
/** Flutter Curves.easeInOutCubic uses a Bezier, not the piecewise cubic equation. */
export function cubic(t:number,x1:number,y1:number,x2:number,y2:number) {
  if(t<=0)return 0;if(t>=1)return 1;
  const sample=(u:number,a:number,b:number)=>3*(1-u)*(1-u)*u*a+3*(1-u)*u*u*b+u*u*u;
  let lo=0,hi=1;
  for(let i=0;i<22;i++){const m=(lo+hi)/2;if(sample(m,x1,x2)<t)lo=m;else hi=m;}
  return sample((lo+hi)/2,y1,y2);
}
export const ease=(t:number)=>cubic(t,.645,.045,.355,1);
export type Weighted<T>={texture:T;weight:number};
export function blend<T>(from:Weighted<T>[],target:T,p:number):Weighted<T>[] {
  const weights=new Map<T,number>();
  const add=(texture:T,w:number)=>{if(w>0)weights.set(texture,(weights.get(texture)||0)+w);};
  for(const item of from)add(item.texture,item.weight*(1-p));add(target,p);
  return [...weights].map(([texture,weight])=>({texture,weight}));
}
export function retainLayers<T>(layers:Weighted<T>[],target:T):Weighted<T>[] {
  const kept=layers.filter(e=>e.weight>=.004).sort((a,b)=>b.weight-a.weight).slice(0,6);
  const selected=kept.length?kept:[{texture:target,weight:1}];
  const total=selected.reduce((s,e)=>s+e.weight,0);
  return selected.map(e=>({...e,weight:e.weight/total}));
}
/** Center square and symmetrical dark bar detection from computeContentSquare. */
export function contentSquare(w:number,h:number,pixels?:Uint8ClampedArray) {
  let left=0,top=0,right=w,bottom=h;
  if(pixels&&Math.abs(w-h)>4&&w>=32&&h>=32){
    const dark=(fixed:number,row:boolean)=>{
      const length=row?w:h,start=Math.round(length*.2),end=Math.round(length*.8),step=Math.max(1,Math.floor((end-start)/16));
      for(let v=start;v<end;v+=step){const i=(row?fixed*w+v:v*w+fixed)*4;if(pixels[i]>18||pixels[i+1]>18||pixels[i+2]>18)return false;}return true;
    };
    const row=w>h,length=row?h:w;let trim=0;
    while(trim<Math.floor(length*.18)&&dark(trim,row)&&dark(length-1-trim,row))trim++;
    if(trim>=4&&length-2*trim>=32){if(row){top=trim;bottom=h-trim;}else{left=trim;right=w-trim;}}
  }
  const cw=right-left,ch=bottom-top,side=Math.min(cw,ch);
  return {x:left+(cw-side)/2,y:top+(ch-side)/2,side};
}
/** Portable three-box Gaussian approximation only for browsers without Canvas filter. */
export function blurRadii(sigma:number) {
  const ideal=Math.sqrt(12*sigma*sigma/3+1);let low=Math.floor(ideal);if(low%2===0)low--;
  const high=low+2,m=Math.round((12*sigma*sigma-3*low*low-12*low-9)/(-4*low-4));
  return Array.from({length:3},(_,i)=>((i<m?low:high)-1)/2);
}
export function blurOpaque(pixels:Uint8ClampedArray,w:number,h:number,sigma=SIGMA) {
  let src=new Float32Array(pixels),dst=new Float32Array(src.length);
  const pass=(radius:number,horizontal:boolean)=>{
    const count=horizontal?h:w,len=horizontal?w:h,stride=horizontal?4:w*4;
    for(let line=0;line<count;line++){
      const base=horizontal?line*w*4:line*4;
      for(let c=0;c<3;c++){
        const index=(x:number)=>base+Math.max(0,Math.min(len-1,x))*stride+c;
        let sum=0;for(let j=-radius;j<=radius;j++)sum+=src[index(j)];
        for(let x=0;x<len;x++){dst[base+x*stride+c]=sum/(2*radius+1);sum+=src[index(x+radius+1)]-src[index(x-radius)];}
      }
    }
    [src,dst]=[dst,src];
  };
  for(const r of blurRadii(sigma)){pass(r,true);pass(r,false);}
  for(let i=0;i<pixels.length;i+=4){pixels[i]=src[i];pixels[i+1]=src[i+1];pixels[i+2]=src[i+2];pixels[i+3]=255;}
  return pixels;
}
