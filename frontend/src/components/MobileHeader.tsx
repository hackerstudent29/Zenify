import { useEffect, useRef } from "react";
import { Link, useLocation, useNavigate } from "react-router-dom";
import { ChevronLeft, Menu, X } from "lucide-react";
import { Sidebar } from "./sidebar";
import { ZenifyLogo } from "./shared/ZenifyLogo";
import { mobileChromeSurface } from "./mobile/glass";
import "./mobile-shell.css";

export function MobileHeader() {
  const drawer = useRef<HTMLDialogElement>(null);
  const location = useLocation();
  const navigate = useNavigate();
  const showBack = !["/", "/library", "/search", "/profile", "/updates"].includes(location.pathname)
    || new URLSearchParams(location.search).has("shelf");
  useEffect(() => { drawer.current?.close(); }, [location.key]);

  return <>
    <header className="zen-mobile-top">
      <button style={mobileChromeSurface} aria-label="Open sidebar" aria-haspopup="dialog"
        onClick={() => drawer.current?.showModal()}><Menu size={22}/></button>
      {showBack && <button style={mobileChromeSurface} aria-label="Go back"
        onClick={() => window.history.state?.idx ? navigate(-1) : navigate("/")}>
        <ChevronLeft size={23}/>
      </button>}
      <Link to="/" style={mobileChromeSurface} aria-label="Zenify Home"><ZenifyLogo size={29}/></Link>
    </header>
    <dialog ref={drawer} className="zen-mobile-drawer" aria-label="Zenify navigation"
      onClick={e => { if (e.target === e.currentTarget) drawer.current?.close(); }}
      onClickCapture={e => { if ((e.target as Element).closest("a")) drawer.current?.close(); }}>
      <div className="h-full">
        <button aria-label="Close sidebar" className="zen-drawer-close" onClick={() => drawer.current?.close()}><X size={22}/></button>
        <Sidebar mobile/>
      </div>
    </dialog>
  </>;
}
