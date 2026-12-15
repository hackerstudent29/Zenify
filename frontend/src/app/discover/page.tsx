import { getTrackCover } from "@/lib/utils";
import { getArtistProfileImage } from "@/lib/utils";
import { useEffect, useMemo, useRef, useState } from "react";
import { useSearchParams, useNavigate } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { useDebounce } from "use-debounce";
import { ArrowLeft, ChevronRight, EllipsisVertical, Music2, Search, Star, X } from "lucide-react";
import { useAuthStore } from "@/store/authStore";
import { usePlayerStore } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";
import { coverCandidates } from "@/lib/utils";
import { SEO } from "@/components/shared/SEO";
import api from "@/lib/api";
import { categories } from "./categories";
import { best, empty, indexLibrary, hits, library, norm, readRecents, type Hit, type Results } from "./catalog";
import "./search.css";
import { MediaCard } from "@/components/shared/MediaCard";
import { ShelfPage } from "@/components/shared/ShelfPage";
import { useShelfNavigation } from "@/lib/shelfNavigation";
import { Link } from "react-router-dom";

const sections = ["Top Results", "Artists", "Albums", "Songs", "Playlists"] as const;
type Section = (typeof sections)[number];
const mobileTiles = [6, 2, 1, 3, 4, 5, 7, 8, 9, 10, ...categories.slice(11).map((_, i) => i + 11)];
const label = { Artists: "Artist", Albums: "Album", Songs: "Song", Playlists: "Playlist", Search: "Search" };
const paths = { Artists: "artist", Albums: "album", Playlists: "playlist" };
const byId = (i: Hit) => i.kind + ":" + i.id;
const mobileQuery = "(max-width: 767px)";

function Cover({ item }: { item: Hit }) {
  const [broken, setBroken] = useState("");
  const image = item.kind === "Artists" ? getArtistProfileImage(item.title)
    : item.kind === "Albums" ? getTrackCover(item, "album")
    : item.kind === "Songs" ? getTrackCover(item.track || item, "song") : item.image;
  return (
    <span className="zs-art" data-round={item.kind === "Artists"}>
      {image && broken !== image ? (
        <img loading="lazy" decoding="async" sizes="auto, (max-width: 767px) 64px, 220px" srcSet={coverCandidates(image)} src={image} alt="" onError={() => setBroken(image)} />
      ) : item.kind === "Search" ? (
        <Search />
      ) : (
        <Music2 />
      )}
    </span>
  );
}

export default function SearchPage() {
  const [params, setParams] = useSearchParams();
  const navigate = useNavigate();
  const shelf = useShelfNavigation();
  const user = useAuthStore((s) => s.user);
  const scope = params.get("scope") === "library";
  const playlist = params.get("playlist") || "";
  const query = (params.get("q") || params.get("query") || "").slice(0, 120);
  const [debounced] = useDebounce(query.trim(), 280);
  const q = debounced.trim();
  const [mobile, setMobile] = useState(() => window.matchMedia(mobileQuery).matches);
  const [focused, setFocused] = useState(false);
  const [menu, setMenu] = useState(false);
  const [section, setSection] = useState<Section>("Top Results");

  const field = useRef<HTMLInputElement>(null);
  const page = useRef<HTMLDivElement>(null);
  const recentKey = "zenify:web-search:" + (user?.id || "guest");
  const [recent, setRecent] = useState(() => readRecents(recentKey));

  const country = user?.country?.toLowerCase() || "in";
  const region = /^[a-z]{2}$/.test(country)
    ? country
    : country === "united states"
      ? "us"
      : country === "united kingdom"
        ? "gb"
        : "in";
  const {data:favorites = user?.preferences?.favoriteArtists || []} = useQuery<{name:string}[]>({
    queryKey:["liked-artists",user?.id], enabled:!!user?.id, staleTime:60000,
    queryFn:async ({signal})=>(await api.get("artists/liked",{signal})).data,
  });
  const active = !!query.trim();
  useEffect(() => {
    const m = window.matchMedia(mobileQuery);
    const update = () => setMobile(m.matches);
    m.addEventListener("change", update);
    return () => m.removeEventListener("change", update);
  }, []);
  useEffect(() => setRecent(readRecents(recentKey)), [recentKey]);
  useEffect(() => {
    setSection("Top Results");
    setMenu(false);

    page.current?.closest("main")?.scrollTo({ top: 0, behavior: "instant" });
  }, [query, scope, playlist]);
  useEffect(() => {
    page.current?.closest("main")?.scrollTo({ top: 0, behavior: "instant" });
  }, [section]);
  function update(text: string, lib = scope, list = "", replace = true) {
    const next = new URLSearchParams();
    if (text) next.set("q", text);
    if (lib) next.set("scope", "library");
    if (list) next.set("playlist", list);
    setParams(next, { replace });
  }
  const catalog = useQuery({
    queryKey: ["web-search", region, q, playlist],
    queryFn: async ({ signal }) =>
      (
        await api.get<Results>("search/web", {
          params: { q, country: region, playlist: playlist || undefined },
          signal,
        })
      ).data,
    enabled: !scope && active && q === query.trim(),
    staleTime: 300000,
    retry: 1,
    refetchOnWindowFocus: false,
  });
  const mine = useQuery({
    queryKey: ["search-library", user?.id],
    queryFn: ({ signal }) => library(signal),
    enabled: scope && !!user,
    staleTime: 30000,
    retry: 1,
  });
  const source = scope ? mine : catalog;
  const all = useMemo(() => hits(source.data || empty), [source.data]);
  const lookup = useMemo(() => (scope ? indexLibrary(all) : null), [scope, all]);
  const items = useMemo(() => (lookup ? lookup(query) : all), [lookup, all, query]);
  const top = useMemo(
    () => best(items, query, favorites.map(a => a.name)),
    [items, query, favorites],
  );
  const loading = source.isLoading || (!scope && query.trim() !== q);
  const visible = (name: Section) => (name === "Top Results" ? top : items.filter((i) => i.kind === name));

  function save(rows: Hit[]) {
    setRecent(rows);
    try {
      localStorage.setItem(recentKey, JSON.stringify(rows.map(({ track, ...meta }) => meta)));
    } catch {}
  }
  function remember(item: Hit) {
    // Never persist stream URLs. Re-resolve a recent song when opened.
    save(
      [item, ...recent.filter((i) => byId(i) !== byId(item) && norm(i.title) !== norm(item.title))].slice(0, 8),
    );
  }
  function go(text: string) {
    setFocused(false);
    field.current?.blur();
    update(text, scope, "", false);
  }
  function open(item: Hit) {
    remember(item);
    if (item.kind === "Search") {
      go(item.title);
      return;
    }
    if (item.kind === "Songs") {
      if (!item.track) {
        go(item.title + " " + item.by);
        return;
      }
      const t = item.track;
      const playable = { ...t, artistId: t.artistId || t.artist?.id, artwork: item.image, streamUrl: t.audioUrl };
      usePlayerStore.getState().setTrack(playable);
      useUIStore.getState().setPlayerMinimized(false);
    } else if (item.id.startsWith("saavn-playlist-")) {
      update(item.title, false, item.id.slice("saavn-playlist-".length), false);
    } else navigate("/" + paths[item.kind] + "/" + encodeURIComponent(item.id));
  }
  function card(i: Hit, mode: "recent" | "top" | "tile" | "song" | "list") {
    const star = i.kind === "Artists" && favorites.some((f) => f.name.toLowerCase() === i.title.toLowerCase());
    const row = mode === "song" || mode === "list";
    const subtitle = mode === "song" || mode === "tile" ? i.by : [label[i.kind], i.by].filter(Boolean).join(" · ");
    return (
      <div className={"zs-item zs-" + mode} key={byId(i)}>
        <button type="button" onClick={() => open(i)} title={i.title}>
          <Cover item={i} />
          <span className="zs-copy">
            <span className="zs-title">
              {i.title}
              {star && <Star size={12} fill="#ffd60a" stroke="none" />}
            </span>
            {subtitle && <span className="zs-by">{subtitle}</span>}
          </span>
        </button>
        {(i.track || i.kind === "Artists" || i.kind === "Albums") && (
          <TrackActionsDropdown
            context={i.kind==="Artists"?"artist":i.kind==="Albums"?"album":"row"}
            track={i.track || {id:i.id, title:i.title, name:i.title, coverUrl:i.image, artistName:i.by}}
            size={20}
            trigger={
              <button type="button" aria-label={"Options for " + i.title} className={row ? "zs-more" : "zs-card-menu"}>
                {mobile ? <EllipsisVertical size={19} /> : <span>•••</span>}
              </button>
            }
          />
        )}
      </div>
    );
  }
  function resultSection(name: Section) {
    const full = section !== "Top Results" || !!playlist;
    const rows = visible(name);
    if (!rows.length) return null;
    const mode = name === "Top Results" ? "top" : name === "Songs" ? "song" : "tile";
    return (
      <section className="zs-section" key={name} data-name={name} data-expanded={full}>
        <h2>
          {playlist ? <button onClick={() => navigate(-1)}><ArrowLeft size={20}/>{query}</button> : <Link className="zen-shelf-heading-link" to={shelf.href(name)} state={{shelfFrom:true}}>{name}<ChevronRight size={21} strokeWidth={3}/></Link>}
        </h2>
        <div className="zs-shelf">
          {(name === "Top Results" && !full ? rows.slice(0, 6) : rows).map((i) => card(i, mode))}
        </div>
      </section>
    );
  }
  const toggle = (
    <div className="zs-switch" role="group" aria-label="Search in">
      {["Zenify Music", "Your Library"].map((name, index) => (
        <button
          key={name}
          aria-pressed={scope === !!index}
          onClick={() => {
            update(query, !!index);
            setMenu(false);
          }}
        >
          {name}
        </button>
      ))}
    </div>
  );
  const isTyping = mobile && (focused || active);
  const landing = !active && !scope;
  const tiles = mobile ? mobileTiles.map((i) => categories[i]) : categories;
  const showRecent = !active && !scope && recent.length > 0;
  if (shelf.selected !== null && !playlist) {
    const selected = sections.find(name => name === shelf.selected);
    const rows = selected ? visible(selected) : [];
    return <ShelfPage title={selected || "Collection"} items={rows.map(item => ({...item, isArtist:item.kind === "Artists"}))} loading={loading} error={source.isError || !selected} retry={source.refetch} parentHref={shelf.parentHref}
      renderItem={(item: Hit) => item.kind === "Songs" && item.track ? <MediaCard appearance="home-artwork" track={{...item.track, coverUrl:item.image || item.track.coverUrl}} contextTracks={rows.flatMap(r=>r.track?[r.track]:[])}/> : <button type="button" className="zen-shelf-custom" onClick={()=>open(item)}><span className={`zen-shelf-custom-art${item.kind === "Artists" ? " is-round" : ""}`}><Cover item={item}/></span><span className="zen-shelf-custom-title">{item.title}</span>{item.by && <span className="zen-shelf-custom-meta">{item.by}</span>}</button>}/>;
  }
  return (
    <div ref={page} className="zs" data-mobile={mobile} data-typing={isTyping}>
      <SEO title="Search" path="/search" />
      <div className="zs-head">
        {mobile && !isTyping && (
          <div className="zs-heading">
            <h1>Search</h1>
            <button aria-label="Search options" aria-expanded={menu} onClick={() => setMenu(!menu)}>
              <EllipsisVertical size={19} />
            </button>
          </div>
        )}
        <form
          className="zs-field"
          role="search"
          onSubmit={(e) => {
            e.preventDefault();
            if (!active) return;
            field.current?.blur();
            setFocused(false);
            remember({ title: query.trim(), kind: "Search", by: "", image: "", id: query.trim() });
          }}
        >
          {isTyping ? (
            <button
              type="button"
              aria-label="Back to search"
              onClick={() => {
                setFocused(false);
                update("");
              }}
            >
              <ArrowLeft size={19} />
            </button>
          ) : (
            <Search size={18} />
          )}
          <input
            ref={field}
            type="search"
            autoComplete="off"
            aria-label="Search music"
            maxLength={120}
            placeholder={scope ? "Search Your Library" : mobile ? "Artists, Songs, Lyrics and more" : "Search"}
            value={query}
            onFocus={() => {
              setFocused(true);
              setMenu(false);
            }}
            onKeyDown={(e) => {
              if (e.key === "Escape") {
                e.preventDefault();
                setFocused(false);
                field.current?.blur();
                update("");
              }
            }}
            onChange={(e) => update(e.target.value, scope, "", active)}
          />
          {active && (
            <button
              type="button"
              aria-label="Clear search"
              onClick={() => {
                update("");
                field.current?.focus();
              }}
            >
              <X size={18} />
            </button>
          )}
        </form>
        {(!mobile || menu || (!active && (focused || scope))) && toggle}
        {mobile && active && !playlist && (
          <div className="zs-tabs" role="group" aria-label="Results">
            {sections.map((name) => (
              <button
                key={name}
                aria-pressed={section === name}
                onClick={(e) => {
                  setSection(name);
                  e.currentTarget.scrollIntoView({ inline: "nearest", block: "nearest" });
                }}
              >
                {name}
              </button>
            ))}
          </div>
        )}
      </div>
      <div className="zs-body">
        {showRecent && (
          <section className="zs-section">
            <h2>
              Recently Searched
              <button className="zs-clear" onClick={() => save([])}>
                Clear
              </button>
            </h2>
            <div className="zs-recents">{recent.map((i) => card(i, "recent"))}</div>
          </section>
        )}
        {landing && (
          <section className="zs-section zs-browse">
            {!mobile && <h2>Browse Categories</h2>}
            <div className="zs-categories">
              {tiles.map((c, index) => (
                <button
                  key={c.title}
                  style={{
                    backgroundColor: [
                      "#ac5e47",
                      "#9250a4",
                      "#a671e5",
                      "#91499d",
                      "#ed597e",
                      "#9566d6",
                      "#f9003c",
                      "#797638",
                    ][index % 8],
                  }}
                  onClick={() => (c.title === "Radio" ? navigate("/radio") : go(c.query))}
                >
                  <img
                    alt=""
                    src={c.image}
                    loading={index < 8 ? "eager" : "lazy"}
                    onError={(e) => (e.currentTarget.hidden = true)}
                  />
                  <span>{c.title}</span>
                </button>
              ))}
            </div>
          </section>
        )}
        {!landing &&
          (scope && !user ? (
            <p className="zs-status">Sign in to search your library.</p>
          ) : loading ? (
            <div className="zs-loading" aria-label="Searching" role="status">
              {Array.from({ length: 6 }, (_, i) => (
                <div key={i} />
              ))}
            </div>
          ) : source.isError ? (
            <div className="zs-status">
              Couldn't load {playlist ? "this playlist" : "results"}.{" "}
              <button onClick={() => source.refetch()}>Try again</button>
            </div>
          ) : !items.length ? (
            <p role="status" className="zs-status">
              {active ? "No results for “" + query + "”" : "Your library is empty."}
            </p>
          ) : mobile ? (
            <div className="zs-listing">
              {(playlist ? items : visible(section)).map((i) => card(i, "list"))}
              {!playlist && !visible(section).length && (
                <p className="zs-status">No {section.toLowerCase()} found.</p>
              )}
            </div>
          ) : playlist ? (
            resultSection("Songs")
          ) : section === "Top Results" ? (
            sections.map(resultSection)
          ) : (
            resultSection(section)
          ))}
      </div>
    </div>
  );
}
