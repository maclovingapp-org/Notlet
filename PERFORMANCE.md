# Performance

Notlet measures itself. Benchmarks are compiled into Release builds but only run when an
environment variable is set. Each prints `NOTLET_METRIC <name> <value>` lines to stderr.

Run them against a **scratch store** so your notes are never touched:

```bash
APP=build/verify/Build/Products/Release/Notlet.app
open -n --stderr /tmp/notlet-metrics.txt --env NOTLET_MEASURE=1 "$APP" \
  --args -NotletStoreName PerfBench -onboardingCompleted YES -teamBannerDismissed YES
```

| Variable | What it measures |
|---|---|
| `NOTLET_MEASURE=1` | Launch (kernel process start → status item), panel prewarm, first and later panel opens, resident memory, main-thread stalls (in-app watchdog) |
| `NOTLET_BENCH=1` | Text engine on a 20,000-word note: Markdown load, RTF decode/encode, Markdown serialization, keystroke latency, word count |
| `NOTLET_BENCH_IMAGES=1` | Opening a dot with 20 display-sized (3840×2160) screenshots: main-thread time, time until every thumbnail is shown, memory. Seeds the scratch store on first run. Add `NOTLET_BENCH_SHOW=1` to open the panel for a visual check |
| `NOTLET_BENCH_REGION=1` | Draw cost of one region-selection drag event on a 5K frozen frame |

## Results of the October 2026 performance pass

MacBook Pro M5 Pro, macOS 27, Release build. The machine was under load (load average 6–26)
throughout, so launch numbers vary by ±50 ms between runs; the A/B row alternated launches of the
old and new builds to cancel that out.

| Measurement | Before | After |
|---|---|---|
| Open a dot with 20 screenshots, main thread | 395–422 ms | 4.2–5.7 ms |
| …until every image is shown | (same 395–422 ms, blocking) | 215–313 ms, non-blocking |
| …resident memory after | 58–60 MB | 64–68 MB |
| Load a 20k-word Markdown note | 67–68 ms | 38–39 ms |
| Region selection, redraw per drag event (5K) | 21.4–21.8 ms | 0.9 ms |
| Launch → status item, A/B alternated (6 pairs) | 188–678 ms (median ~200) | 175–224 ms (median ~207) — no change |
| Keystroke in a 20k-word note (median / max) | 0.7 / 1.8–2.1 ms | 0.7 / 1.6–1.8 ms — no measurable change |
| Idle CPU, wakeups, memory | 0.0 %, 0, 32 MB | 0.0 %, 0–1, 33 MB |

Not benchmarked (work removed rather than sped up, so there is nothing comparable to time): per-save
widget snapshots no longer serialize open notes on the main thread and skip the write and widget
reload when nothing visible changed; per-save word counts reuse the footer's count; launch word
counts run in the background; the text view no longer hit-tests layout on every mouse move;
backup file names use prebuilt format styles instead of a new `DateFormatter` per name.

## Profiling with Instruments

- **Time Profiler** + **Hangs**: open the panel, switch dots, type in a long note, paste images.
- **Allocations** (with "Mark Generation"): open each dot, close the panel, repeat; generations
  should be flat after the first pass.
- **Leaks**: open and close Settings, Backups and the region overlay several times.
- **Energy Log / `top -stats pid,cpu,idlew`**: idle with the panel closed should be 0 % CPU and no
  wakeups.
