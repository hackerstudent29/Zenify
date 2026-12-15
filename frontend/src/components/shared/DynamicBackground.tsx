"use client";

import { usePlayerStore } from "@/store/player";
import React from 'react';
import { useReactiveBgStore, type ReactiveBgSettings } from '@/store/reactiveBgStore';
import { ArtworkMeshBackground, type ArtworkMeshBackgroundProps } from './ArtworkMeshBackground';
import { StaticAlbumBackground } from './StaticAlbumBackground';

export type DynamicBackgroundProps=ArtworkMeshBackgroundProps&{surface:keyof ReactiveBgSettings;mode?:'static'|'flow'};
export const DynamicBackground=React.memo(function DynamicBackground({surface,mode,palette,...props}:DynamicBackgroundProps){
  const playing=usePlayerStore(s=>s.isPlaying);
  const enabled=useReactiveBgStore(s=>s.reactiveBg[surface]);
  const [hydrated,setHydrated]=React.useState(()=>useReactiveBgStore.persist.hasHydrated());
  React.useEffect(()=>{const unsubscribe=useReactiveBgStore.persist.onFinishHydration(()=>setHydrated(true));if(useReactiveBgStore.persist.hasHydrated())setHydrated(true);return unsubscribe;},[]);
  if(!hydrated||!enabled)return null;
  if(mode==='static')return <StaticAlbumBackground coverUrl={props.coverUrl} covers={props.covers} palette={palette} className={props.className}/>;
  const coverUrl=props.coverUrl==='/logo.png'&&surface!=='other'?undefined:props.coverUrl;
  return <ArtworkMeshBackground {...props} paused={props.paused || !playing} coverUrl={coverUrl} palette={palette}/>;
});
export default DynamicBackground;
