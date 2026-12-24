"use client";
import React,{useCallback,useEffect,useRef,useState} from "react";
import Link from "next/link";
import {ChevronRight,ChevronLeft,Plus,Check,Mic} from "lucide-react";
import {useShelfNavigation} from "@/lib/shelfNavigation";
import {MediaCard} from "@/components/shared/MediaCard";
import {TrackActionsDropdown} from "@/components/shared/TrackActionsDropdown";
import {SwiftUIPlay,SwiftUIPause,SwiftUIEllipsis} from "@/components/ui/SwiftUIIcons";
import {getMediaUrl,getArtistProfileImage,getTrackCover,formatDisplayTitle,isUrlHostname} from "@/lib/utils";
import {useAlbumLike} from "@/hooks/useAlbumLike";
import {type ArtistShelfData,releaseHref,releaseDate,yearOf} from "../artistLayout";
function isExplicit(item:any){return item?.isExplicit===true || item?.explicit===true || item?.contentRating==="explicit";}
function nameOf(item:any){return formatDisplayTitle(item?.title || item?.name || "");}
function coverOf(item:any){return getMediaUrl(item?.coverUrl || item?.artwork || item?.imageUrl || item?.image || item?.avatarUrl,"image") || "/logo.png";}
function Latest({item,artist}:{item:any;artist:any}){
  const href=releaseHref(item);const count=Number(item.trackCount ?? item.songCount ?? (item.isSingle?1:0));
  const {isLiked,toggleLike,isLoading}=useAlbumLike(href.startsWith("/album/")?String(item.id):undefined,{...item,artistName:artist.name});
  return <section className="zen-artist-latest"><h2>Latest Release</h2><div className="zen-artist-latest-body">
    <Link href={href} className="zen-artist-latest-art"><img src={getTrackCover({...item,artist:item.artist || artist},href.startsWith("/album/")?"album":"song")} alt={nameOf(item)} loading="lazy"/></Link>
    <div className="zen-artist-latest-meta">{releaseDate(item)&&<span className="zen-artist-date">{releaseDate(item)}</span>}
      <Link className="zen-artist-latest-title" href={href}>{nameOf(item)}</Link>
      {count>0&&<span className="zen-artist-count">{count} {count===1?"song":"songs"}</span>}
      {href.startsWith("/album/")&&<button className="zen-artist-add" type="button" disabled={isLoading} aria-label={isLiked?"Remove release from favourites":"Add release to favourites"} onClick={toggleLike}>{isLiked?<Check size={19}/>:<Plus size={19}/>}</button>}
    </div></div></section>;
}
function TrackRow({track,artist,current,playing,onPlay}:{track:any;artist:any;current:boolean;playing:boolean;onPlay:()=>void}){
  const title=nameOf(track); const sub=[track.album?.title || track.albumTitle,yearOf(track)].filter(Boolean).join(" · ") || artist.name;
  return <div className={`zen-artist-song ${current?"is-current":""}`}>
    <button className="zen-artist-song-main" type="button" onClick={onPlay} aria-label={`${current&&playing?"Pause":"Play"} ${title}`}>
      <span className="zen-artist-song-art"><img src={getTrackCover(track)} alt="" loading="lazy"/><span className="zen-artist-song-overlay">{current&&playing?<SwiftUIPause size={26}/>:<SwiftUIPlay size={26}/>}</span></span>
      <span className="zen-artist-song-meta"><span>{title}</span><small>{sub}</small></span>
    </button><TrackActionsDropdown track={track} context="row" align="end" trigger={<button type="button" className="zen-artist-song-more" aria-label={`More options for ${title}`}><SwiftUIEllipsis size={21}/></button>}/>
  </div>;
}
export function ArtistOverview({artist,tracks,latest,currentTrackId,playing,onPlay}:{artist:any;tracks:any[];latest:any;currentTrackId?:string;playing:boolean;onPlay:(t:any)=>void}){
  const shelf=useShelfNavigation();
  if(!latest&&!tracks.length)return null;
  const visible=tracks.slice(0,6);
  return <div className={`zen-artist-overview ${latest&&tracks.length?"has-latest":""}`}>
    {latest&&<Latest item={latest} artist={artist}/>}
    {!!tracks.length&&<section className="zen-artist-top"><h2>{tracks.length>6?<Link href={shelf.href("top-songs")} className="zen-shelf-heading-link" state={{shelfFrom:true}}>Top Songs <ChevronRight size={21}/></Link>:"Top Songs"}</h2>
      <div className={`zen-artist-songs ${visible.length<=3?"is-short":""}`} style={{"--song-rows":Math.ceil(visible.length/2)} as React.CSSProperties}>
        {visible.map(track=><TrackRow key={track.id} track={track} artist={artist} current={track.id===currentTrackId} playing={playing} onPlay={()=>onPlay(track)}/>)}
      </div></section>}
  </div>;
}
function SimilarCard({item}:{item:any}){
  const src=getArtistProfileImage(item);const [failed,setFailed]=useState(false);
  return <Link href={releaseHref(item,"artist")} className="zen-artist-similar-card"><span className="zen-artist-similar-art">{src!=="/logo.png"&&!isUrlHostname(src,"ui-avatars.com")&&!failed?<img src={src} alt="" loading="lazy" onError={()=>setFailed(true)}/>:<Mic size={65} strokeWidth={1.5} aria-hidden/>}</span><span>{nameOf(item)}</span></Link>;
}
export function ArtistShelf({title,kind,items}:ArtistShelfData){
  const ref=useRef<HTMLDivElement>(null);const [edges,setEdges]=useState([false,false]); const shelf=useShelfNavigation();
  const check=useCallback(()=>{const el=ref.current;if(el)setEdges([el.scrollLeft>3,el.scrollLeft<el.scrollWidth-el.clientWidth-3]);},[]);
  useEffect(()=>{check();const el=ref.current;if(!el)return;const ro=new ResizeObserver(check);ro.observe(el);return()=>ro.disconnect();},[items.length,check]);
  const scroll=(dir:number)=>{const el=ref.current;if(el)el.scrollBy({left:dir*el.clientWidth*.88,behavior:window.matchMedia("(prefers-reduced-motion: reduce)").matches?"instant":"smooth"});};
  if(!items.length)return null;
  const canExpand=kind==="artist"?items.length>8:kind==="essential"?items.length>4:items.length>5;
  return <section className={`zen-artist-shelf zen-artist-shelf-${kind}`}><h2>{canExpand?<Link href={shelf.href(`artist:${title}`)} className="zen-shelf-heading-link" state={{shelfFrom:true}}>{title}<ChevronRight size={21}/></Link>:title}</h2>
    <div className="zen-artist-shelf-wrap">
      {edges[0]&&<button className="zen-artist-arrow left" onClick={()=>scroll(-1)} aria-label={`Scroll ${title} left`}><ChevronLeft/></button>}
      {edges[1]&&<button className="zen-artist-arrow right" onClick={()=>scroll(1)} aria-label={`Scroll ${title} right`}><ChevronRight/></button>}
      <div ref={ref} className="zen-artist-shelf-scroll" onScroll={check}>{items.map((item,index)=><div key={item.id} className={`zen-artist-cell ${isExplicit(item)&&kind!=="artist"?"has-explicit":""}`}>{kind==="artist"?<SimilarCard item={item}/>:<>
        <MediaCard appearance="home-artwork" index={index} track={{...item,title:nameOf(item),coverUrl:coverOf(item),artwork:coverOf(item),isAlbum:kind==="album"||kind==="essential",isPlaylist:kind==="playlist",isArtist:false,href:releaseHref(item,kind),subtitle:kind==="essential"?(item.description || item.editorialNotes?.short || yearOf(item)):kind==="album"?yearOf(item):item.subtitle,contextTracks:undefined}}/>
        {isExplicit(item)&&<span className="zen-artist-explicit" aria-label="Explicit content" title="Explicit content">E</span>}
      </>}</div>)}</div>
    </div></section>;
}
