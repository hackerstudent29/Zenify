import { NavLink, Link } from "react-router-dom";
import { AccountMenu } from "./top-bar";
import { ZenifyLogo } from "./shared/ZenifyLogo";
import "./sidebar.css";

const icons = {
  Search: <><circle cx="10" cy="10" r="6" /><path d="m14.5 14.5 5 5"/></>,
  Home: <><path d="M3.5 10 12 3l8.5 7v10a1 1 0 0 1-1 1h-15a1 1 0 0 1-1-1Z"/><path fill="currentColor" stroke="none" d="M9 21v-7h6v7"/></>,
  New: [4,13.5].flatMap(x => [4,13.5].map(y => <rect key={x+"-"+y} x={x} y={y} width="6.5" height="6.5" rx="1"/>)),
  "Recently Added": <><circle cx="12" cy="12" r="8.8"/><path d="M12 5.8V12H6.5"/></>,
  Artists: <><path d="m5 18 9-11 3 3-11 9-2 1Z" /><path d="M14 6a3.8 3.8 0 0 1 5.4 5.4ZM12 14v6" fill="currentColor"/></>,
  Albums: <><rect x="4.8" y="7" width="14.4" height="14.5" rx="2"/><path d="M6.5 4.5h11M8 2h8"/></>,
  Songs: <path stroke="none" fill="currentColor" d="M11.3 5q0-1 .9-1.2l4.5-1q1-.2 1 .8v2.8q0 .7-.8.9l-4.2.9v9.5c0 4.4-6.1 4.2-6.1 1.2 0-2 1.8-2.7 4.7-3.2Z"/>,
  "All Playlists": [3.5,10,16.5].flatMap(x => [3.5,10,16.5].map(y => <rect key={x+"-"+y} x={x} y={y} width="4" height="4" rx=".8"/>)),
  "Favourite Songs": <><rect x="3" y="3" width="18" height="18" rx="2"/><path stroke="none" fill="currentColor" d="m12 5.8 1.8 4.4 4.7.3-3.6 3 1.2 4.7-4.1-2.6-4.1 2.6 1.2-4.7-3.6-3 4.7-.3Z"/></>,
};

function Row({ label, to }: { label: keyof typeof icons; to: string }) {
  return <NavLink end className="zen-nav-row" to={to}>
    <svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.35" strokeLinejoin="round" strokeLinecap="round">{icons[label]}</svg>
    {label}
  </NavLink>;
}

export function Sidebar({mobile=false}: {mobile?:boolean}) {
  return <div id="tour-sidebar" data-tour="sidebar" className="zen-nav">
    <Link className="zen-nav-brand" to="/" aria-label="Zenify Home"><ZenifyLogo size={40} /></Link>
    <nav aria-label="Music" id="tour-sidebar-nav" data-tour="sidebar-nav">
      <Row label="Search" to="/search" />
      <Row label="Home" to="/" />
      <Row label="New" to="/new" />
      <div id="tour-sidebar-library" data-tour="sidebar-library">
        <h2>Library</h2>
        <Row label="Recently Added" to="/library" />
        <Row label="Artists" to="/library/artists" />
        <Row label="Albums" to="/library/albums" />
        <Row label="Songs" to="/library/songs" />
        <h2>Playlists</h2>
        <Row label="All Playlists" to="/playlists" />
        <Row label="Favourite Songs" to="/liked" />
      </div>
    </nav>
    <footer>{mobile ? <Link className="zen-nav-row" to="/profile">Profile &amp; Settings</Link> : <AccountMenu sidebar />}</footer>
  </div>;
}
