#!/usr/bin/env bash
set -euo pipefail
ROOT="${1:-audiobook-app}"
mkdir -p "$ROOT" && cd "$ROOT"
mkdir -p src/{components,hooks,lib} public/icons functions/src alignment

# ============ ROOT ============
cat > package.json <<'EOF'
{
  "name": "personal-audiobook",
  "private": true,
  "type": "module",
  "scripts": {
    "dev": "vite",
    "build": "tsc -b && vite build",
    "preview": "vite preview",
    "deploy": "npm run build && cd functions && npm run build && cd .. && firebase deploy"
  },
  "dependencies": {
    "react": "^18.3.1",
    "react-dom": "^18.3.1"
  },
  "devDependencies": {
    "@types/react": "^18.3.12",
    "@types/react-dom": "^18.3.1",
    "@vitejs/plugin-react": "^4.3.3",
    "autoprefixer": "^10.4.20",
    "postcss": "^8.4.49",
    "tailwindcss": "^3.4.15",
    "typescript": "^5.6.3",
    "vite": "^5.4.11"
  }
}
EOF

cat > vite.config.ts <<'EOF'
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  server: {
    proxy: {
      "/api": "http://localhost:5001/YOUR_PROJECT/us-central1/api",
    },
  },
  build: { outDir: "dist" },
});
EOF

cat > tailwind.config.js <<'EOF'
export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        charcoal: "#1a1f1a",
        forest: "#2a3329",
        ivory: "#f4efe6",
        gold: "#c9a961",
      },
      fontFamily: {
        serif: ["Georgia", "serif"],
      },
    },
  },
  plugins: [],
};
EOF

cat > postcss.config.js <<'EOF'
export default { plugins: { tailwindcss: {}, autoprefixer: {} } };
EOF

cat > tsconfig.json <<'EOF'
{
  "compilerOptions": {
    "target": "ES2020",
    "lib": ["ES2020", "DOM", "DOM.Iterable"],
    "module": "ESNext",
    "moduleResolution": "bundler",
    "jsx": "react-jsx",
    "strict": true,
    "skipLibCheck": true,
    "resolveJsonModule": true,
    "isolatedModules": true,
    "noEmit": true,
    "esModuleInterop": true,
    "allowSyntheticDefaultImports": true,
    "types": ["vite/client"]
  },
  "include": ["src"]
}
EOF

cat > index.html <<'EOF'
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
    <meta name="theme-color" content="#1a1f1a" />
    <link rel="manifest" href="/manifest.webmanifest" />
    <title>Personal Audiobook</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.tsx"></script>
  </body>
</html>
EOF

cat > .env.example <<'EOF'
# Frontend
VITE_AUDIO_FILE_ID=
VITE_PDF_FILE_ID=

# Cloud Functions (put these in functions/.env)
GOOGLE_CLIENT_ID=
GOOGLE_CLIENT_SECRET=
OAUTH_REDIRECT_URI=https://REGION-PROJECT.cloudfunctions.net/api/auth/callback
APP_URL=https://YOUR_PROJECT.web.app
EOF

cat > firebase.json <<'EOF'
{
  "hosting": {
    "public": "dist",
    "ignore": ["firebase.json", "**/.*", "**/node_modules/**"],
    "rewrites": [
      { "source": "/api/**", "function": "api" },
      { "source": "**", "destination": "/index.html" }
    ],
    "headers": [
      {
        "source": "/sw.js",
        "headers": [{ "key": "Cache-Control", "value": "no-cache" }]
      }
    ]
  },
  "functions": {
    "source": "functions",
    "runtime": "nodejs20"
  }
}
EOF

cat > .firebaserc.example <<'EOF'
{ "projects": { "default": "YOUR_FIREBASE_PROJECT_ID" } }
EOF

# ============ SRC ============
cat > src/main.tsx <<'EOF'
import React from "react";
import ReactDOM from "react-dom/client";
import App from "./App";
import "./index.css";

if ("serviceWorker" in navigator) {
  window.addEventListener("load", () => {
    navigator.serviceWorker.register("/sw.js").catch(console.error);
  });
}

ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode><App /></React.StrictMode>
);
EOF

cat > src/index.css <<'EOF'
@tailwind base;
@tailwind components;
@tailwind utilities;

html, body, #root { height: 100%; }
body {
  background: #1a1f1a;
  color: #f4efe6;
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
  overscroll-behavior: none;
}
input[type="range"] { -webkit-appearance: none; appearance: none; height: 4px; border-radius: 2px; background: rgba(244,239,230,0.15); }
input[type="range"]::-webkit-slider-thumb { -webkit-appearance: none; width: 16px; height: 16px; border-radius: 50%; background: #c9a961; }
input[type="range"]::-moz-range-thumb { width: 16px; height: 16px; border-radius: 50%; background: #c9a961; border: 0; }
EOF

cat > src/types.ts <<'EOF'
export interface Chapter { id: string; title: string; start: number; end: number; }
export interface WordTimestamp { word: string; start: number; end: number; score?: number; }
export interface TranscriptSegment {
  id: string; chapterId?: string; start: number; end: number;
  text: string; words?: WordTimestamp[]; page?: number;
}
EOF

cat > src/hooks/useAudioPlayer.ts <<'EOF'
import { useRef, useState, useEffect, useCallback } from "react";

export function useAudioPlayer(fileId: string) {
  const audioRef = useRef<HTMLAudioElement | null>(null);
  const [isPlaying, setIsPlaying] = useState(false);
  const [currentTime, setCurrentTime] = useState(0);
  const [duration, setDuration] = useState(0);
  const [buffering, setBuffering] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!fileId) return;
    const audio = new Audio();
    audio.preload = "metadata";
    audio.src = `/api/audio/${fileId}`;
    audioRef.current = audio;

    const onTime = () => setCurrentTime(audio.currentTime);
    const onDur = () => setDuration(Number.isFinite(audio.duration) ? audio.duration : 0);
    const onPlay = () => setIsPlaying(true);
    const onPause = () => setIsPlaying(false);
    const onWaiting = () => setBuffering(true);
    const onCanPlay = () => setBuffering(false);
    const onError = () => setError("Playback error. Your Drive session may have expired.");

    audio.addEventListener("timeupdate", onTime);
    audio.addEventListener("loadedmetadata", onDur);
    audio.addEventListener("durationchange", onDur);
    audio.addEventListener("play", onPlay);
    audio.addEventListener("pause", onPause);
    audio.addEventListener("waiting", onWaiting);
    audio.addEventListener("canplay", onCanPlay);
    audio.addEventListener("error", onError);

    return () => {
      audio.pause();
      audio.removeEventListener("timeupdate", onTime);
      audio.removeEventListener("loadedmetadata", onDur);
      audio.removeEventListener("durationchange", onDur);
      audio.removeEventListener("play", onPlay);
      audio.removeEventListener("pause", onPause);
      audio.removeEventListener("waiting", onWaiting);
      audio.removeEventListener("canplay", onCanPlay);
      audio.removeEventListener("error", onError);
      audio.src = "";
    };
  }, [fileId]);

  const play = useCallback(() => audioRef.current?.play().catch(() => {}), []);
  const pause = useCallback(() => audioRef.current?.pause(), []);
  const toggle = useCallback(() => {
    const a = audioRef.current; if (!a) return;
    if (a.paused) a.play().catch(() => {}); else a.pause();
  }, []);
  const seek = useCallback((t: number) => {
    const a = audioRef.current; if (!a) return;
    a.currentTime = Math.max(0, Math.min(t, a.duration || t));
  }, []);
  const skip = useCallback((d: number) => {
    const a = audioRef.current; if (!a) return;
    a.currentTime = Math.max(0, Math.min((a.currentTime || 0) + d, a.duration || 0));
  }, []);
  const setRate = useCallback((r: number) => {
    if (audioRef.current) audioRef.current.playbackRate = r;
  }, []);

  return { audioRef, isPlaying, currentTime, duration, buffering, error,
    play, pause, toggle, seek, skip, setRate };
}
EOF

cat > src/hooks/useMediaSession.ts <<'EOF'
import { useEffect } from "react";

export function useMediaSession(
  title: string, artist: string, artwork: string,
  handlers: {
    play: () => void; pause: () => void;
    seekBackward: (d: number) => void; seekForward: (d: number) => void;
    seekTo: (t: number) => void;
  }
) {
  useEffect(() => {
    if (!("mediaSession" in navigator)) return;
    navigator.mediaSession.metadata = new MediaMetadata({
      title, artist, album: "Personal Audiobook",
      artwork: [{ src: artwork, sizes: "512x512", type: "image/svg+xml" }],
    });
    navigator.mediaSession.setActionHandler("play", handlers.play);
    navigator.mediaSession.setActionHandler("pause", handlers.pause);
    navigator.mediaSession.setActionHandler("seekbackward", (d) =>
      handlers.seekBackward(d.seekOffset || 10));
    navigator.mediaSession.setActionHandler("seekforward", (d) =>
      handlers.seekForward(d.seekOffset || 10));
    navigator.mediaSession.setActionHandler("seekto", (d) =>
      handlers.seekTo(d.seekTime || 0));
    if ("setPositionState" in navigator.mediaSession)
      navigator.mediaSession.playbackState = "playing";
    return () => {
      ["play","pause","seekbackward","seekforward","seekto"].forEach(a =>
        navigator.mediaSession!.setActionHandler(a, null));
    };
  }, [title, artist, artwork, handlers]);
}
EOF

cat > src/hooks/useProgress.ts <<'EOF'
import { useEffect, useRef } from "react";

const KEY = "audiobook-progress";

export function useProgress(
  currentTime: number, duration: number,
  onRestore: (t: number) => void
) {
  const restored = useRef(false);
  useEffect(() => {
    if (restored.current || !duration) return;
    const raw = localStorage.getItem(KEY);
    if (raw) {
      try {
        const { position, fileDuration } = JSON.parse(raw);
        if (fileDuration && Math.abs(fileDuration - duration) < 2)
          onRestore(position);
      } catch {}
    }
    restored.current = true;
  }, [duration, onRestore]);

  useEffect(() => {
    if (!duration) return;
    const id = setInterval(() => {
      localStorage.setItem(KEY, JSON.stringify({ position: currentTime, fileDuration: duration }));
    }, 3000);
    return () => clearInterval(id);
  }, [currentTime, duration]);
}
EOF

cat > src/components/Transcript.tsx <<'EOF'
import { useMemo, useRef, useEffect, useState } from "react";
import { TranscriptSegment } from "../types";

interface Props {
  segments: TranscriptSegment[];
  currentTime: number;
  onSeek: (t: number) => void;
  synchronized: boolean;
  visible: boolean;
  onToggle: () => void;
}

export function Transcript({ segments, currentTime, onSeek, synchronized, visible, onToggle }: Props) {
  const [manualScroll, setManualScroll] = useState(false);
  const activeRef = useRef<HTMLDivElement>(null);

  const activeSegment = useMemo(() => {
    if (!synchronized) return null;
    return segments.find((s) => currentTime >= s.start && currentTime <= s.end);
  }, [segments, currentTime, synchronized]);

  const activeWord = useMemo(() => {
    if (!activeSegment?.words) return null;
    return activeSegment.words.find((w) => currentTime >= w.start && currentTime <= w.end);
  }, [activeSegment, currentTime]);

  useEffect(() => {
    if (manualScroll || !activeRef.current) return;
    activeRef.current.scrollIntoView({ behavior: "smooth", block: "center" });
  }, [activeSegment?.id, manualScroll]);

  if (!visible) {
    return (
      <button onClick={onToggle}
        className="fixed bottom-36 right-4 z-40 rounded-full bg-gold/90 px-4 py-2 text-sm text-charcoal shadow-lg">
        Show transcript
      </button>
    );
  }

  return (
    <section className="relative flex-1 overflow-hidden">
      <div className="flex items-center justify-between px-4 py-2">
        <span className="text-xs uppercase tracking-widest text-ivory/50">
          {synchronized ? "Synchronized transcript" : "Transcript · not synchronized"}
        </span>
        <div className="flex gap-2">
          <button onClick={() => setManualScroll((v) => !v)}
            className="rounded-full border border-ivory/20 px-3 py-1 text-xs text-ivory/70">
            {manualScroll ? "Auto-scroll" : "Manual scroll"}
          </button>
          <button onClick={onToggle}
            className="rounded-full border border-ivory/20 px-3 py-1 text-xs text-ivory/70">
            Hide
          </button>
        </div>
      </div>
      <div className="h-full overflow-y-auto px-4 pb-40 scroll-smooth"
        onWheel={() => setManualScroll(true)}
        onTouchMove={() => setManualScroll(true)}>
        {segments.length === 0 && (
          <p className="mt-8 text-center text-sm text-ivory/40">
            No transcript loaded. Run the alignment pipeline or upload transcript.json.
          </p>
        )}
        {segments.map((seg) => {
          const isActive = seg.id === activeSegment?.id;
          return (
            <div key={seg.id} ref={isActive ? activeRef : undefined}
              onClick={() => synchronized && onSeek(seg.start)}
              className={`mb-4 cursor-pointer rounded-lg px-3 py-2 transition-opacity duration-500 ${
                isActive ? "bg-ivory/10 opacity-100" : "opacity-40"
              }`}>
              {seg.words && synchronized ? (
                <p className="text-lg leading-relaxed text-ivory">
                  {seg.words.map((w, i) => (
                    <span key={i}
                      onClick={(e) => { e.stopPropagation(); onSeek(w.start); }}
                      className={activeWord === w ? "rounded bg-gold/30 px-0.5 text-gold" : ""}>
                      {w.word}{" "}
                    </span>
                  ))}
                </p>
              ) : (
                <p className="text-lg leading-relaxed text-ivory/80">{seg.text}</p>
              )}
            </div>
          );
        })}
      </div>
    </section>
  );
}
EOF

cat > src/components/ChapterList.tsx <<'EOF'
import { Chapter } from "../types";

interface Props { chapters: Chapter[]; currentTime: number; onSeek: (t: number) => void; }

export function ChapterList({ chapters, currentTime, onSeek }: Props) {
  if (chapters.length === 0) return null;
  return (
    <div className="max-h-32 overflow-y-auto border-t border-ivory/10 px-4 py-2">
      {chapters.map((c) => {
        const active = currentTime >= c.start && currentTime <= c.end;
        return (
          <button key={c.id} onClick={() => onSeek(c.start)}
            className={`block w-full rounded px-2 py-1 text-left text-xs ${
              active ? "text-gold" : "text-ivory/50"
            }`}>
            {c.title}
          </button>
        );
      })}
    </div>
  );
}
EOF

cat > src/components/SetupScreen.tsx <<'EOF'
import { useState } from "react";

interface Props { onConfigured: (fileId: string) => void; }

export function SetupScreen({ onConfigured }: Props) {
  const [fileId, setFileId] = useState("");
  const [authState, setAuthState] = useState<"idle"|"checking"|"ok"|"error">("idle");

  async function checkAuth() {
    setAuthState("checking");
    try {
      const r = await fetch("/api/auth/url");
      const { url } = await r.json();
      window.location.href = url;
    } catch {
      setAuthState("error");
    }
  }

  return (
    <main className="flex min-h-[100dvh] flex-col items-center justify-center bg-charcoal px-6 text-ivory">
      <h1 className="font-serif text-3xl text-gold">Personal Audiobook</h1>
      <p className="mt-2 text-center text-sm text-ivory/60">
        Connect your Google Drive, then paste the file ID of your audiobook.
      </p>

      <div className="mt-8 w-full max-w-md space-y-4">
        <button onClick={checkAuth}
          className="w-full rounded-lg border border-gold/40 px-4 py-3 text-sm text-gold hover:bg-gold/10">
          {authState === "checking" ? "Redirecting…" :
           authState === "error" ? "Auth failed — retry" :
           "1. Connect Google Drive"}
        </button>

        <div>
          <label className="block text-xs uppercase tracking-wider text-ivory/50">
            2. Audio file ID (from drive.google.com/file/d/&lt;ID&gt;/view)
          </label>
          <input value={fileId} onChange={(e) => setFileId(e.target.value)}
            placeholder="1AbC..."
            className="mt-1 w-full rounded-lg bg-ivory/5 px-3 py-2 text-ivory outline-none focus:ring-1 focus:ring-gold" />
        </div>

        <button disabled={!fileId}
          onClick={() => onConfigured(fileId)}
          className="w-full rounded-lg bg-gold px-4 py-3 text-sm font-medium text-charcoal disabled:opacity-40">
          Continue
        </button>
      </div>
    </main>
  );
}
EOF

cat > src/App.tsx <<'EOF'
import { useCallback, useEffect, useMemo, useState } from "react";
import { useAudioPlayer } from "./hooks/useAudioPlayer";
import { useMediaSession } from "./hooks/useMediaSession";
import { useProgress } from "./hooks/useProgress";
import { Transcript } from "./components/Transcript";
import { ChapterList } from "./components/ChapterList";
import { SetupScreen } from "./components/SetupScreen";
import { TranscriptSegment, Chapter } from "./types";

const ENV_FILE_ID = import.meta.env.VITE_AUDIO_FILE_ID || "";
const SPEEDS = [0.75, 1, 1.25, 1.5, 1.75, 2];

export default function App() {
  const [fileId, setFileId] = useState<string>(
    ENV_FILE_ID || localStorage.getItem("fileId") || ""
  );
  const [transcript, setTranscript] = useState<TranscriptSegment[]>([]);
  const [chapters, setChapters] = useState<Chapter[]>([]);
  const [synchronized, setSynchronized] = useState(false);
  const [transcriptVisible, setTranscriptVisible] = useState(true);
  const [rate, setRate] = useState(1);
  const [sleepMinutes, setSleepMinutes] = useState<number | null>(null);

  const player = useAudioPlayer(fileId);

  useEffect(() => {
    if (!fileId) return;
    fetch("/api/transcript")
      .then((r) => (r.ok ? r.json() : null))
      .then((data) => {
        if (!data) return;
        setTranscript(data.segments || []);
        setChapters(data.chapters || []);
        setSynchronized(!!data.synchronized);
      })
      .catch(() => {});
  }, [fileId]);

  useProgress(player.currentTime, player.duration, (t) => player.seek(t));

  const handlers = useMemo(() => ({
    play: player.play,
    pause: player.pause,
    seekBackward: (d: number) => player.skip(-d),
    seekForward: (d: number) => player.skip(d),
    seekTo: (t: number) => player.seek(t),
  }), [player]);

  useMediaSession("Personal Audiobook", "Audiobook", "/artwork-placeholder.svg", handlers);

  useEffect(() => {
    if (!sleepMinutes) return;
    const id = setTimeout(() => { player.pause(); setSleepMinutes(null); }, sleepMinutes * 60_000);
    return () => clearTimeout(id);
  }, [sleepMinutes, player]);

  const handleConfigured = useCallback((id: string) => {
    localStorage.setItem("fileId", id);
    setFileId(id);
  }, []);

  if (!fileId) return <SetupScreen onConfigured={handleConfigured} />;

  const activeChapter = chapters.find(
    (c) => player.currentTime >= c.start && player.currentTime <= c.end
  );

  return (
    <main className="flex h-[100dvh] flex-col bg-charcoal text-ivory">
      <header className="px-4 pt-6">
        <p className="text-xs uppercase tracking-[0.2em] text-gold/70">Now listening</p>
        <h1 className="mt-1 font-serif text-2xl text-ivory">Personal Audiobook</h1>
        <p className="mt-1 text-sm text-ivory/50">{activeChapter?.title || "Chapter"}</p>
      </header>

      <div className="px-4 pt-4">
        <input type="range" min={0} max={player.duration || 0} step={0.1}
          value={player.currentTime}
          onChange={(e) => player.seek(Number(e.target.value))}
          className="w-full" />
        <div className="flex justify-between text-xs text-ivory/40">
          <span>{fmt(player.currentTime)}</span>
          <span>-{fmt((player.duration || 0) - player.currentTime)}</span>
        </div>
      </div>

      <Transcript segments={transcript} currentTime={player.currentTime}
        onSeek={player.seek} synchronized={synchronized}
        visible={transcriptVisible} onToggle={() => setTranscriptVisible((v) => !v)} />

      <footer className="border-t border-ivory/10 bg-charcoal/95 px-4 pb-8 pt-4 backdrop-blur">
        <div className="flex items-center justify-center gap-6">
          <button onClick={() => player.skip(-10)} className="text-2xl">↺10</button>
          <button onClick={() => player.skip(-5)} className="text-lg">↺5</button>
          <button onClick={player.toggle}
            className="flex h-16 w-16 items-center justify-center rounded-full bg-gold text-2xl text-charcoal">
            {player.isPlaying ? "❚❚" : "▶"}
          </button>
          <button onClick={() => player.skip(5)} className="text-lg">5↻</button>
          <button onClick={() => player.skip(10)} className="text-2xl">10↻</button>
        </div>

        <div className="mt-4 flex items-center justify-between text-xs text-ivory/60">
          <select value={rate}
            onChange={(e) => { const r = Number(e.target.value); setRate(r); player.setRate(r); }}
            className="rounded border border-ivory/20 bg-transparent px-2 py-1">
            {SPEEDS.map((s) => <option key={s} value={s}>{s}x</option>)}
          </select>

          <div className="flex gap-2">
            {[15, 30, 60].map((m) => (
              <button key={m}
                onClick={() => setSleepMinutes(sleepMinutes === m ? null : m)}
                className={`rounded-full border px-3 py-1 ${
                  sleepMinutes === m ? "border-gold text-gold" : "border-ivory/20"
                }`}>
                {m}m
              </button>
            ))}
          </div>
        </div>

        {player.error && <p className="mt-2 text-center text-xs text-red-400">{player.error}</p>}
        {player.buffering && <p className="mt-2 text-center text-xs text-gold">Buffering…</p>}
      </footer>

      <ChapterList chapters={chapters} currentTime={player.currentTime} onSeek={player.seek} />
    </main>
  );
}

function fmt(s: number) {
  if (!Number.isFinite(s)) return "0:00";
  const m = Math.floor(s / 60);
  const sec = Math.floor(s % 60);
  return `${m}:${sec.toString().padStart(2, "0")}`;
}
EOF

# ============ PUBLIC ============
cat > public/manifest.webmanifest <<'EOF'
{
  "name": "Personal Audiobook",
  "short_name": "Audiobook",
  "start_url": "/",
  "display": "standalone",
  "background_color": "#1a1f1a",
  "theme_color": "#1a1f1a",
  "icons": [
    { "src": "/icons/icon-192.png", "sizes": "192x192", "type": "image/png" },
    { "src": "/icons/icon-512.png", "sizes": "512x512", "type": "image/png" }
  ]
}
EOF

cat > public/sw.js <<'EOF'
const CACHE = "audiobook-shell-v1";
const SHELL = ["/", "/index.html", "/manifest.webmanifest", "/artwork-placeholder.svg"];

self.addEventListener("install", (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL)));
  self.skipWaiting();
});

self.addEventListener("activate", (e) => {
  e.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k)))
    )
  );
});

self.addEventListener("fetch", (e) => {
  const url = new URL(e.request.url);
  // NEVER intercept audio or transcript — audio uses Range requests that the browser must handle
  if (url.pathname.startsWith("/api/")) return;
  e.respondWith(caches.match(e.request).then((c) => c || fetch(e.request)));
});
EOF

cat > public/artwork-placeholder.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">
  <rect width="512" height="512" fill="#1a1f1a"/>
  <circle cx="256" cy="256" r="140" fill="none" stroke="#c9a961" stroke-width="3" opacity="0.5"/>
  <text x="256" y="270" font-family="Georgia" font-size="48" fill="#c9a961" text-anchor="middle">AB</text>
</svg>
EOF

# ============ FUNCTIONS ============
cat > functions/package.json <<'EOF'
{
  "name": "audiobook-functions",
  "engines": { "node": "20" },
  "main": "lib/index.js",
  "scripts": { "build": "tsc", "serve": "npm run build && firebase emulators:start --only functions" },
  "dependencies": {
    "cors": "^2.8.5",
    "express": "^4.21.1",
    "firebase-admin": "^13.0.1",
    "firebase-functions": "^6.1.0",
    "googleapis": "^144.0.0"
  },
  "devDependencies": {
    "@types/cors": "^2.8.17",
    "@types/express": "^4.17.21",
    "typescript": "^5.6.3"
  }
}
EOF

cat > functions/tsconfig.json <<'EOF'
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "outDir": "lib",
    "esModuleInterop": true,
    "strict": true,
    "skipLibCheck": true,
    "resolveJsonModule": true
  },
  "include": ["src"]
}
EOF

cat > functions/src/firebase.ts <<'EOF'
import * as admin from "firebase-admin";
if (!admin.apps.length) admin.initializeApp();
export const db = admin.firestore();
export const bucket = admin.storage().bucket();
EOF

cat > functions/src/auth.ts <<'EOF'
import { Request, Response } from "express";
import { google } from "googleapis";
import { db } from "./firebase";

const CLIENT_ID = process.env.GOOGLE_CLIENT_ID!;
const CLIENT_SECRET = process.env.GOOGLE_CLIENT_SECRET!;
const REDIRECT_URI = process.env.OAUTH_REDIRECT_URI!;

export const oauth2Client = new google.auth.OAuth2(CLIENT_ID, CLIENT_SECRET, REDIRECT_URI);

const SCOPES = [
  "https://www.googleapis.com/auth/drive.file",
  "https://www.googleapis.com/auth/drive.metadata.readonly",
];

export async function getAuthUrl(_req: Request, res: Response) {
  const url = oauth2Client.generateAuthUrl({
    access_type: "offline",
    prompt: "consent",
    scope: SCOPES,
    include_granted_scopes: true,
  });
  res.json({ url });
}

export async function oauthCallback(req: Request, res: Response) {
  const code = req.query.code as string;
  if (!code) return res.status(400).send("Missing code");
  const { tokens } = await oauth2Client.getToken(code);
  if (!tokens.refresh_token) {
    return res.status(400).send("No refresh token. Revoke app access in your Google account and retry.");
  }
  await db.collection("private").doc("driveAuth").set({
    refresh_token: tokens.refresh_token,
    access_token: tokens.access_token,
    expiry_date: tokens.expiry_date,
    updatedAt: Date.now(),
  });
  res.redirect(process.env.APP_URL || "/");
}

export async function getDriveClient() {
  const doc = await db.collection("private").doc("driveAuth").get();
  const data = doc.data();
  if (!data?.refresh_token) throw new Error("NO_REFRESH_TOKEN");
  oauth2Client.setCredentials({
    refresh_token: data.refresh_token,
    access_token: data.access_token,
    expiry_date: data.expiry_date,
  });
  oauth2Client.on("tokens", async (tokens) => {
    const patch: any = { updatedAt: Date.now() };
    if (tokens.access_token) patch.access_token = tokens.access_token;
    if (tokens.expiry_date) patch.expiry_date = tokens.expiry_date;
    if (tokens.refresh_token) patch.refresh_token = tokens.refresh_token;
    await db.collection("private").doc("driveAuth").update(patch);
  });
  return google.drive({ version: "v3", auth: oauth2Client });
}
EOF

cat > functions/src/driveProxy.ts <<'EOF'
import { Request, Response } from "express";
import { getDriveClient } from "./auth";

export async function streamAudio(req: Request, res: Response) {
  const fileId = req.params.fileId;
  const range = req.headers.range;

  try {
    const drive = await getDriveClient();
    const driveRes = await drive.files.get(
      { fileId, alt: "media", supportsAllDrives: true },
      {
        responseType: "stream",
        headers: range ? { Range: range } : undefined,
        validateStatus: () => true,
      }
    );

    const status = driveRes.status;
    const headers = driveRes.headers;
    res.status(status);
    if (headers["content-range"]) res.setHeader("Content-Range", headers["content-range"]);
    if (headers["content-length"]) res.setHeader("Content-Length", headers["content-length"]);
    res.setHeader("Accept-Ranges", "bytes");
    res.setHeader("Content-Type", headers["content-type"] || "audio/mpeg");
    res.setHeader("Cache-Control", "no-store");

    if (status === 416) return res.end();
    driveRes.data.pipe(res);
    req.on("close", () => driveRes.data.destroy());
  } catch (e: any) {
    console.error("streamAudio error", e?.message);
    if (e?.message === "NO_REFRESH_TOKEN")
      return res.status(401).json({ error: "AUTH_REQUIRED" });
    res.status(502).json({ error: "DRIVE_STREAM_FAILED" });
  }
}
EOF

cat > functions/src/transcript.ts <<'EOF'
import { Request, Response } from "express";
import { bucket } from "./firebase";

export async function getTranscript(req: Request, res: Response) {
  const key = (req.query.key as string) || "transcript.json";
  const file = bucket.file(`transcripts/${key}`);
  const [exists] = await file.exists();
  if (!exists) {
    return res.status(404).json({
      available: false,
      reason: "NO_ALIGNMENT",
      message: "Run alignment/align.py and upload transcript.json to Cloud Storage.",
    });
  }
  res.setHeader("Cache-Control", "public, max-age=3600");
  file.createReadStream().pipe(res);
}
EOF

cat > functions/src/index.ts <<'EOF'
import * as functions from "firebase-functions";
import express from "express";
import cors from "cors";
import { getAuthUrl, oauthCallback } from "./auth";
import { streamAudio } from "./driveProxy";
import { getTranscript } from "./transcript";

const app = express();
app.use(cors({ origin: true }));
app.use(express.json());

app.get("/auth/url", getAuthUrl);
app.get("/auth/callback", oauthCallback);
app.get("/audio/:fileId", streamAudio);
app.get("/transcript", getTranscript);

export const api = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .https.onRequest(app);
EOF

# ============ ALIGNMENT ============
cat > alignment/requirements.txt <<'EOF'
whisperx
pypdf
EOF

cat > alignment/align.py <<'EOF'
# Offline pipeline: PDF → normalized text + WhisperX forced alignment → transcript.json
# Run: pip install -r requirements.txt && python align.py
import whisperx, json, subprocess, os
from pypdf import PdfReader

AUDIO = "audiobook.mp3"
PDF = "book.pdf"
CHUNK_SEC = 1800  # 30-minute chunks
OVERLAP = 30

def extract_pages(pdf_path):
    reader = PdfReader(pdf_path)
    return [{"page": i + 1, "text": (p.extract_text() or "").strip()}
            for i, p in enumerate(reader.pages)]

def align_chunk(audio_path, language="hi"):
    model = whisperx.load_model("large-v3", device="cpu", compute_type="int8")
    result = model.transcribe(audio_path, language=language)
    model_a, meta = whisperx.load_align_model(language_code=language, device="cpu")
    return whisperx.align(result["segments"], model_a, meta, audio_path, device="cpu")

def main():
    pages = extract_pages(PDF)
    duration = float(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_entries", "format=duration",
        "-of", "default=nw=1:nk=1", AUDIO]).strip())

    segments, start, idx = [], 0, 0
    while start < duration:
        end = min(start + CHUNK_SEC + OVERLAP, duration)
        chunk = f"chunk_{idx}.wav"
        subprocess.run(["ffmpeg", "-y", "-i", AUDIO, "-ss", str(start),
            "-t", str(end - start), "-ac", "1", "-ar", "16000", chunk], check=True)
        aligned = align_chunk(chunk, language="hi")
        for seg in aligned["segments"]:
            seg["start"] += start; seg["end"] += start
            if seg.get("words"):
                for w in seg["words"]:
                    w["start"] += start; w["end"] += start
            segments.append(seg)
        os.remove(chunk)
        start = end - OVERLAP; idx += 1

    segments.sort(key=lambda s: s["start"])
    deduped = []
    for s in segments:
        if not deduped or s["start"] >= deduped[-1]["end"] - 1:
            deduped.append(s)

    total_chars = sum(len(p["text"]) for p in pages)
    acc = 0; chapters = []
    for p in pages:
        start_t = (acc / total_chars) * duration
        acc += len(p["text"])
        end_t = (acc / total_chars) * duration
        chapters.append({"id": f"page-{p['page']}", "title": f"Page {p['page']}",
                         "start": start_t, "end": end_t})

    with open("transcript.json", "w", encoding="utf-8") as f:
        json.dump({"synchronized": True, "segments": deduped, "chapters": chapters},
                  f, ensure_ascii=False, indent=2)
    print(f"Wrote transcript.json: {len(deduped)} segments, {len(chapters)} chapters")

if __name__ == "__main__":
    main()
EOF

# ============ README ============
cat > README.md <<'EOF'
# Personal Audiobook PWA

A minimalist, mobile-first audiobook player for one private Google Drive audiobook.

## Prerequisites
- Node 20+
- Firebase CLI (`npm i -g firebase-tools`)
- A Firebase project with Firestore + Storage + Functions + Hosting enabled
- Google Cloud OAuth client (Web) with redirect URI `https://REGION-PROJECT.cloudfunctions.net/api/auth/callback`
- Scopes: `drive.file`, `drive.metadata.readonly`

## Setup
```bash
cp .env.example .env
# Fill in VITE_AUDIO_FILE_ID (from drive.google.com/file/d/<ID>/view)
cp .firebaserc.example .firebaserc   # set your Firebase project ID

cat > functions/.env <<ENV
GOOGLE_CLIENT_ID=...
GOOGLE_CLIENT_SECRET=...
OAUTH_REDIRECT_URI=https://REGION-PROJECT.cloudfunctions.net/api/auth/callback
APP_URL=https://YOUR_PROJECT.web.app
ENV

npm install
cd functions && npm install && npm run build && cd ..
firebase deploy --only functions,hosting
