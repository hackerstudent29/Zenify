import { useEffect, useState, type CSSProperties, type ReactNode } from "react";
import { Link, useLocation, useNavigate } from "react-router-dom";
import { ChevronLeft } from "lucide-react";
import { MediaCard } from "./MediaCard";
import { SEO } from "./SEO";
import { normalizeShelfItem, shelfQueue } from "@/lib/shelfNavigation";
import { applyArtworkTheme, resetArtworkTheme, extractArtworkAverageColor } from "@/lib/theme";
import { getTrackCover } from "@/lib/utils";
import "@/app/home-layout.css";
import "@/app/shelf-page.css";

type Props = { title: string; items: any[]; kind?: string; loading?: boolean; error?: boolean; parentHref?: string; retry?: () => unknown; renderItem?: (item: any, index: number) => ReactNode };
export function ShelfPage({ title, items, kind, loading, error, parentHref, retry, renderItem }: Props) {
  const location = useLocation();
  const navigate = useNavigate();
  const normalized = items.filter(item => item?.id && (item.title || item.name)).map(item => normalizeShelfItem(item, kind));
  const queue = shelfQueue(normalized);
  const artists = normalized.length > 0 && normalized.every(item => item.isArtist);
  const leadCover = normalized.length > 0 ? getTrackCover(normalized[0]) : "";
  const [shelfRgb, setShelfRgb] = useState<[number, number, number] | null>(null);
  useEffect(() => {
    if (!leadCover || leadCover === "/logo.png") return;
    let cancelled = false;
    void extractArtworkAverageColor(leadCover).then((rgb) => {
      if (cancelled || !rgb) return;
      setShelfRgb(rgb);
      applyArtworkTheme(rgb[0], rgb[1], rgb[2]);
    });
    return () => { cancelled = true; };
  }, [leadCover]);
  useEffect(() => () => resetArtworkTheme(), []);
  return <div className="zen-shelf-page" style={shelfRgb ? ({ "--album-rgb": shelfRgb.join(", ") } as CSSProperties) : undefined}>
    <SEO title={`${title} – Zenify`} />
    <header className="zen-shelf-heading">
      {parentHref && <Link to={parentHref} className="zen-shelf-back" aria-label="Back to collection" onClick={event => { if (location.state?.shelfFrom && !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey) { event.preventDefault(); navigate(-1); } }}><ChevronLeft size={22}/></Link>}
      <h1 className="music-section-title">{title}</h1>
    </header>
    {loading && !normalized.length ? <div className="zen-shelf-grid" aria-busy="true" aria-label="Loading collection">{Array.from({length:10}, (_,i)=><div key={i} className="zen-shelf-skeleton"/>)}</div>
      : error && !normalized.length ? <div className="zen-shelf-status" role="alert">Couldn't load this collection. {retry && <button onClick={()=>void retry()}>Try again</button>}</div>
      : !normalized.length ? <p className="zen-shelf-status" role="status">No items available in this collection.</p>
      : <div className={`zen-shelf-grid${artists ? " zen-shelf-artists" : ""}`}>
          {normalized.map((item,index)=><div className="zen-shelf-cell" key={`${item.id}-${index}`}>
            {renderItem ? renderItem(item,index) : <MediaCard appearance="home-artwork" track={item} index={index} contextTracks={queue}/>}
            {(item.explicit === true || item.isExplicit === true || item.contentRating === "explicit") && !item.isArtist && <span className="zen-shelf-explicit" title="Explicit content" aria-label="Explicit content">E</span>}
          </div>)}
        </div>}
  </div>;
}
