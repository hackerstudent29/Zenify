import test from 'node:test';
import assert from 'node:assert/strict';
import { dimensions, coverLayers, ease, blend, retainLayers, contentSquare, blurOpaque, blurRadii, SATURATION_MATRIX, TEXTURE_FADE_MS, PALETTE_FADE_MS } from '../src/components/shared/nativeArtMeshMath.ts';

test('Flutter 1/8-resolution overscan on mobile and desktop',()=>{
  assert.deepEqual(dimensions(390,844),{w:63,h:137});
  assert.deepEqual(dimensions(1920,1080),{w:312,h:176});
  assert.deepEqual(dimensions(1,1),{w:8,h:8});
});
test('three artwork layers match native geometry and rotation periods',()=>{
  const {side,layers}=coverLayers(100,200,0);
  assert.equal(side,260);assert.deepEqual(layers.map(l=>[l.x,l.y]),[[0,0],[-95,-140],[-50,140]]);
  assert.ok(coverLayers(100,200,120).layers[0].rotation===0);
  assert.equal(coverLayers(100,200,90).layers[1].rotation,0);
  assert.equal(coverLayers(100,200,70).layers[2].orbit,0);
  assert.ok(Math.abs(coverLayers(100,200,30).layers[0].rotation+Math.PI/2)<1e-12);
});
test('Flutter saturation preserves neutral hues',()=>{
  for(let r=0;r<3;r++)assert.ok(Math.abs(SATURATION_MATRIX.slice(r*3,r*3+3).reduce((a,b)=>a+b,0)-1)<1e-12);
});
test('Flutter Bezier fade is monotonic and not the old piecewise cubic',()=>{
  assert.equal(ease(0),0);assert.equal(ease(1),1);assert.ok(Math.abs(ease(.5)-.516875)<.00001);
  for(let i=1;i<=100;i++)assert.ok(ease(i/100)>=ease((i-1)/100));
  assert.equal(TEXTURE_FADE_MS,720);assert.equal(PALETTE_FADE_MS,420);
});
test('rapid skips preserve current mixture, normalized and limited to six source layers',()=>{
  let from=[{texture:'A',weight:1}];let current=blend(from,'B',.4);
  assert.deepEqual(current,[{texture:'A',weight:.6},{texture:'B',weight:.4}]);
  from=retainLayers(current,'B');assert.deepEqual(blend(from,'C',0),current);
  for(let i=0;i<100;i++){current=blend(from,`song-${i}`,.3);from=retainLayers(current,`song-${i}`);assert.ok(from.length<=6);assert.ok(Math.abs(from.reduce((a,b)=>a+b.weight,0)-1)<1e-12);}
});
test('dark symmetric letterbox rows trimmed before native center square',()=>{
  const w=120,h=90,a=new Uint8ClampedArray(w*h*4);for(let y=0;y<h;y++)for(let x=0;x<w;x++){const i=(y*w+x)*4;a[i]=y>=10&&y<h-10?120:0;a[i+3]=255;}
  assert.deepEqual(contentSquare(w,h,a),{x:25,y:10,side:70});
  assert.deepEqual(contentSquare(w,h),{x:15,y:0,side:90});
});
test('portrait pillarbox columns trimmed and asymmetrical borders retained',()=>{
  const w=90,h=120,a=new Uint8ClampedArray(w*h*4);for(let y=0;y<h;y++)for(let x=0;x<w;x++){const i=(y*w+x)*4;a[i]=x>=10&&x<w-10?200:0;a[i+3]=255;}
  assert.deepEqual(contentSquare(w,h,a),{x:10,y:25,side:70});
  for(let y=0;y<h;y++)a[(y*w+w-1)*4]=200;
  assert.deepEqual(contentSquare(w,h,a),{x:0,y:15,side:90});
});
test('portable Gaussian blur preserves solid colour and opaque edges',()=>{
  const w=31,h=25,a=new Uint8ClampedArray(w*h*4);for(let i=0;i<a.length;i+=4)a.set([120,50,180,255],i);
  const before=a.slice();blurOpaque(a,w,h);assert.deepEqual(a,before);assert.equal(blurRadii(8.5).length,3);
});
test('portable blur spreads an impulse symmetrically',()=>{
  const w=81,h=81,a=new Uint8ClampedArray(w*h*4);a.fill(0);for(let i=3;i<a.length;i+=4)a[i]=255;
  for(let y=36;y<=44;y++)for(let x=36;x<=44;x++)a[(y*w+x)*4]=255;
  blurOpaque(a,w,h);const center=a[(40*w+40)*4];assert.ok(center>0&&center<255);assert.equal(a[(40*w+30)*4],a[(40*w+50)*4]);assert.equal(a[(30*w+40)*4],a[(50*w+40)*4]);
});
