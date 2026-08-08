import { useState, useEffect, useRef } from 'react';
import { palette, pillFill, geometry, font } from './tokens';

// A row of dot-like rounded bars driven by random RMS (simulated) since we don't have live RMS right now.
function DottedWaveform({ active }) {
  const canvasRef = useRef(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    
    let raf = 0;
    const N = 16;
    let t = 0;
    
    const draw = () => {
      const dpr = window.devicePixelRatio || 1;
      const w = canvas.clientWidth;
      const h = canvas.clientHeight;
      if (canvas.width !== w * dpr || canvas.height !== h * dpr) {
        canvas.width = w * dpr;
        canvas.height = h * dpr;
      }
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);
      
      const dotW = 2.4;
      const gap = (w - N * dotW) / (N - 1);
      t = performance.now();
      ctx.fillStyle = palette.waveBar;
      
      for (let i = 0; i < N; i++) {
        // Idle shimmer so the dotted line reads as "listening" even in near-silence.
        const shimmer = 0.12 + 0.06 * Math.abs(Math.sin(t / 260 + i * 0.7));
        // Fake active audio amplitude if active
        const simulatedAudio = active ? Math.abs(Math.sin(t / 150 + i * 0.5)) * 0.8 : 0;
        const amp = Math.max(shimmer, simulatedAudio);
        const bh = 3 + amp * 20; // 3px dot → up to ~23px bar
        const x = i * (dotW + gap);
        const y = (h - bh) / 2;
        ctx.beginPath();
        ctx.roundRect(x, y, dotW, bh, dotW / 2);
        ctx.fill();
      }
      raf = requestAnimationFrame(draw);
    };
    
    raf = requestAnimationFrame(draw);
    return () => cancelAnimationFrame(raf);
  }, [active]);

  return <canvas ref={canvasRef} style={{ width: "100%", height: 28 }} />;
}

function CancelButton() {
  return (
    <div
      title="Cancel"
      style={{
        flex: "0 0 auto",
        width: 26,
        height: 26,
        borderRadius: 9999,
        background: "rgba(255,255,255,0.16)",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        color: "#fff",
        fontSize: 15,
        lineHeight: 1,
      }}
    >
      ✕
    </div>
  );
}

function StopButton() {
  return (
    <div
      title="Stop"
      style={{
        flex: "0 0 auto",
        width: 26,
        height: 26,
        borderRadius: 9999,
        background: "#FF5A52",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
      }}
    >
      <div style={{ width: 9, height: 9, borderRadius: 2, background: "#fff" }} />
    </div>
  );
}

function App() {
  const [state, setState] = useState("idle");
  const [message, setMessage] = useState("");

  useEffect(() => {
    // Listen for state changes from the main process
    if (window.electronAPI) {
      window.electronAPI.onStateChange((event, newState, msg) => {
        setState(newState);
        if (msg) setMessage(msg);
        else setMessage('');
        
        if (newState === 'done' || newState === 'error') {
          setTimeout(() => {
            setState('idle');
            setMessage('');
          }, 3500);
        }
      });
    }
  }, []);

  const recording = state === "recording" || state === "locked";
  const isIdle = state === "idle";
  const processing = state === "transcribing" || state === "cleaning";
  
  let statusText = "Done";
  if (state === "transcribing") statusText = "Transcribing…";
  if (state === "cleaning") statusText = "Cleaning up…";
  if (state === "error") statusText = message || "Something's off";
  if (state === "cancelled") statusText = "Discarded";

  // Pill dimensions per state.
  const dims = isIdle
    ? { w: 76, h: 16 }
    : recording
      ? { w: 250, h: 44 }
      : { w: 180, h: 36 };

  const motionEase = "cubic-bezier(0.05,0.6,0.4,0.95)";

  return (
    <div
      style={{
        position: "fixed",
        inset: 0,
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        fontFamily: font.ui,
        userSelect: "none",
      }}
    >
      <div
        aria-label={`WhimprFlow ${state}`}
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: recording ? "space-between" : "center",
          gap: 10,
          height: dims.h,
          width: dims.w,
          padding: recording ? "0 8px" : 0,
          background: pillFill.base,
          border: `1px solid rgba(255,255,255,0.10)`,
          borderRadius: 9999,
          boxShadow: pillFill.shadow,
          color: palette.pillText,
          transition: `width ${geometry.morphMs}ms ${motionEase}, height ${geometry.morphMs}ms ${motionEase}`,
          overflow: "hidden",
          fontSize: 13,
        }}
      >
        {isIdle ? null : recording ? (
          <>
            <CancelButton />
            <div style={{ flex: 1, minWidth: 0, opacity: 0.8 }}>
              <DottedWaveform active={true} />
            </div>
            <StopButton />
          </>
        ) : (
          <span style={{ color: palette.pillTextMuted, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis", padding: "0 10px" }}>
            {statusText}
          </span>
        )}
      </div>
    </div>
  );
}

export default App;