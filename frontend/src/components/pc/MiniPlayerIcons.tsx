// Optical dimensions in CSS pixels at 125% display scaling.
export function MiniTransport({ action }: { action: "play" | "pause" | "previous" | "next" | "shuffle" | "repeat" | "queue" }) {
  const skip = <path d="M1.7 4.4Q.3 3.6.3 5.35v9.3q0 1.75 1.4.95l8.9-5.15v4.2q0 1.75 1.4.95l8.3-4.8q1.35-.8 0-1.6L12 4.4q-1.4-.8-1.4.95v4.2Z" />;
  const symbols = {
    previous: <g transform="translate(21 0) scale(-1 1)">{skip}</g>,
    next: skip,
    pause: <><rect x="3.5" y=".75" width="5.6" height="18.5" rx="1.35"/><rect x="12" y=".75" width="5.6" height="18.5" rx="1.35"/></>,
    play: <path d="M3 .7Q1.5-.1 1.5 1.9v16.2q0 2 1.6 1.2L18 11q1.6-1 0-2Z"/>,
    shuffle: <>
      <path d="M3.6 6.6h2.2c4.2 0 4.6 6.8 8.2 6.8h1.3M3.6 13.4h2.2c1.1 0 1.9-.6 2.7-1.7m3-3.9c.8-.9 1.5-1.2 2.6-1.2h1.2" fill="none" stroke="currentColor" strokeWidth="1.55" strokeLinecap="round"/>
      <path d="M14.4 4.2q0-.8.7-.4l3.1 2.3q.65.5 0 1L15.1 9.4q-.7.4-.7-.4Zm0 6.8q0-.8.7-.4l3.1 2.3q.65.5 0 1l-3.1 2.3q-.7.4-.7-.4Z"/>
    </>,
    repeat: <>
      <path d="M4.4 9.4q0-2.8 3-2.8H13m3.6 4q0 2.8-3 2.8H8" stroke="currentColor" strokeWidth="1.65" strokeLinecap="round" fill="none"/>
      <path d="M11.7 4.2q0-.85.7-.4l2.9 2.3q.6.5 0 1l-2.9 2.3q-.7.45-.7-.4ZM9.3 11q0-.85-.7-.4l-2.9 2.3q-.6.5 0 1l2.9 2.3q.7.45.7-.4Z"/>
    </>,
    queue: [5.8,10,14.2].map(y => <g key={y}><circle cx="4" cy={y} r=".94"/><path d={"M6.8 "+y+"h10.5"} stroke="currentColor" strokeWidth="1.25" strokeLinecap="round"/></g>),
  };
  return <svg aria-hidden="true" width="21" height="20" viewBox="0 0 21 20" fill="currentColor">{symbols[action]}</svg>;
}

export function MiniSpeaker({ volume }: { volume: number }) {
  return <svg aria-hidden="true" width="20" height="20" viewBox="0 0 20 20" fill="currentColor">
    <path d="M1 7q0-.8.8-.8H5L9 3q1-.75 1 .55v12.9q0 1.3-1 .55l-4-3.2H1.8q-.8 0-.8-.8Z"/>
    <g stroke="currentColor" strokeWidth="1.25" strokeLinecap="round" fill="none">
      {volume === 0 ? <path d="m13 8 4 4m0-4-4 4"/> : <path d="M13.5 7a5 5 0 0 1 0 6"/>}
      {volume > .45 && <path d="M16.4 4.8a8.5 8.5 0 0 1 0 10.4"/>}
    </g>
  </svg>;
}
