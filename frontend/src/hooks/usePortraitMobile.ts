"use client";
import { useEffect,useState } from "react";
import { useIsMobile } from "./useIsMobile";
export function usePortraitMobile(breakpoint=768){
 const narrow=useIsMobile(breakpoint);const [portrait,setPortrait]=useState(true);
 useEffect(()=>{const q=window.matchMedia("(orientation: portrait)");const sync=()=>setPortrait(q.matches);sync();q.addEventListener("change",sync);return()=>q.removeEventListener("change",sync)},[]);
 return narrow&&portrait;
}
