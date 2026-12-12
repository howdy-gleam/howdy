//// A welcome page for a new Howdy app, to serve from a route while the app
//// has nothing of its own to show yet:
////
//// ```gleam
//// controller.new("")
//// |> controller.get("/", welcome.handler)
//// ```
////
//// The page is a single HTML document. Its styles and its one small script
//// are inline, and it loads nothing from the network.

import gleam/http/response.{type Response}
import howdy/content.{type Content}
import howdy/controller.{type GuardedContext}

/// A handler that answers with the welcome page. It works in any
/// controller, guarded or not.
pub fn handler(ctx: GuardedContext(guarded)) -> Response(Content) {
  controller.html(ctx, page())
}

/// The welcome page, as a complete HTML document.
pub fn page() -> String {
  head <> body
}

const docs = "https://tryhowdy.dev/docs"

const head = "<!doctype html>
<html lang='en'>
<head>
<meta charset='utf-8'>
<meta name='viewport' content='width=device-width, initial-scale=1'>
<meta name='color-scheme' content='light dark'>
<title>Howdy! Your app is running</title>
<link rel='icon' href='data:image/svg+xml,<svg xmlns=%22http://www.w3.org/2000/svg%22 viewBox=%220 0 100 100%22><text y=%22.9em%22 font-size=%2290%22>👋</text></svg>'>
<style>
@layer base, layout, components, motion;

@layer base {
  :root {
    color-scheme: light dark;
    --sun: oklch(0.86 0.15 85);
    --ember: oklch(0.75 0.17 55);
    --rose: oklch(0.7 0.18 10);
    --bg: light-dark(oklch(0.985 0.01 85), oklch(0.16 0.02 265));
    --surface: light-dark(oklch(1 0 0 / 0.72), oklch(0.23 0.025 265 / 0.55));
    --border: light-dark(oklch(0.25 0.03 265 / 0.1), oklch(1 0 0 / 0.08));
    --text: light-dark(oklch(0.24 0.03 265), oklch(0.96 0.01 85));
    --muted: light-dark(oklch(0.46 0.03 265), oklch(0.74 0.02 265));
    --shadow: light-dark(oklch(0.24 0.03 265), oklch(0.08 0.02 265));
    --radius: 22px;
    --display: ui-rounded, 'SF Pro Rounded', 'Nunito', 'Varela Round', system-ui, sans-serif;
    --sans: system-ui, -apple-system, 'Segoe UI', Roboto, 'Helvetica Neue', sans-serif;
    --mono: ui-monospace, 'SF Mono', 'JetBrains Mono', 'Cascadia Code', Menlo, Consolas, monospace;
  }

  *, *::before, *::after { box-sizing: border-box; }

  html { -webkit-text-size-adjust: 100%; }

  body {
    margin: 0;
    min-height: 100dvh;
    background: var(--bg);
    color: var(--text);
    font: 400 1rem/1.6 var(--sans);
    -webkit-font-smoothing: antialiased;
    overflow-x: clip;
  }

  a { color: inherit; }

  :focus-visible {
    outline: 2px solid var(--ember);
    outline-offset: 3px;
    border-radius: 8px;
  }

  h1, h2, h3, p { margin: 0; }

  code {
    padding: 0.1em 0.4em;
    border-radius: 6px;
    background: color-mix(in oklch, var(--text) 8%, transparent);
    font: 0.88em var(--mono);
  }
  h1, h2 { text-wrap: balance; }
  p { text-wrap: pretty; }
}

@layer layout {
  .backdrop {
    position: fixed;
    inset: 0;
    z-index: -1;
    pointer-events: none;
    overflow: hidden;

    & .blob {
      position: absolute;
      width: 42vmax;
      aspect-ratio: 1;
      border-radius: 50%;
      filter: blur(90px);
      opacity: light-dark(0.45, 0.32);
    }
    & .blob:nth-child(1) { background: var(--sun); top: -18vmax; left: -10vmax; }
    & .blob:nth-child(2) { background: var(--rose); top: 10vmax; right: -16vmax; }
    & .blob:nth-child(3) { background: var(--ember); bottom: -24vmax; left: 30vw; }

    & .dots {
      position: absolute;
      inset: 0;
      background-image: radial-gradient(var(--border) 1.2px, transparent 1.2px);
      background-size: 26px 26px;
      mask-image: radial-gradient(ellipse 70% 60% at 50% 30%, black, transparent);
    }

    & .grain {
      position: absolute;
      inset: -50%;
      opacity: light-dark(0.05, 0.07);
      background-image: url('data:image/svg+xml,<svg xmlns=%22http://www.w3.org/2000/svg%22 width=%22200%22 height=%22200%22><filter id=%22n%22><feTurbulence type=%22fractalNoise%22 baseFrequency=%22.85%22 numOctaves=%223%22 stitchTiles=%22stitch%22/></filter><rect width=%22100%25%22 height=%22100%25%22 filter=%22url(%23n)%22/></svg>');
    }
  }

  .shell {
    width: min(100% - 2rem, 72rem);
    margin-inline: auto;
  }

  .topbar {
    position: sticky;
    top: 0;
    z-index: 10;
    backdrop-filter: blur(14px) saturate(1.4);
    -webkit-backdrop-filter: blur(14px) saturate(1.4);
    background: color-mix(in oklch, var(--bg) 70%, transparent);
    border-bottom: 1px solid var(--border);

    & .shell {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 1rem;
      min-height: 4rem;
    }
  }

  .features {
    padding-block: clamp(3rem, 8vw, 5rem);

    & > header {
      display: grid;
      gap: 0.5rem;
      margin-bottom: 2rem;
      max-width: 40rem;
    }
  }

  .grid {
    list-style: none;
    margin: 0;
    padding: 0;
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(min(100%, 20rem), 1fr));
    gap: 1rem;
  }

  footer {
    border-top: 1px solid var(--border);
    color: var(--muted);
    font-size: 0.9rem;

    & .shell {
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      gap: 0.75rem 2rem;
      padding-block: 2rem;
    }
  }
}

@layer components {
  .logo {
    display: block;
    aspect-ratio: 720 / 271;
    background: url('data:image/webp;base64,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') center / contain no-repeat;
  }

  .brand {
    display: block;
    border-radius: 10px;

    & .logo { height: 2.25rem; }
  }

  .nav {
    display: flex;
    gap: 0.25rem;

    & a {
      padding: 0.45rem 0.8rem;
      border-radius: 999px;
      color: var(--muted);
      font-size: 0.925rem;
      font-weight: 500;
      text-decoration: none;
      transition: color 0.2s, background-color 0.2s;

      &:hover {
        color: var(--text);
        background: color-mix(in oklch, var(--text) 7%, transparent);
      }
    }
  }

  .actions {
    display: flex;
    flex-wrap: wrap;
    gap: 0.75rem;
    margin-top: 1rem;
  }

  .button {
    display: inline-flex;
    align-items: center;
    gap: 0.5rem;
    padding: 0.85rem 1.35rem;
    border-radius: 999px;
    font-weight: 600;
    text-decoration: none;
    transition: transform 0.2s cubic-bezier(.2, .8, .2, 1), box-shadow 0.2s, background-color 0.2s;

    &:hover { transform: translateY(-2px); }
    &:active { transform: translateY(0); }

    & .arrow { transition: translate 0.2s; }
    &:hover .arrow { translate: 3px 0; }

    &.primary {
      color: oklch(0.2 0.03 265);
      background: linear-gradient(135deg, var(--sun), var(--ember));
      box-shadow: 0 8px 24px -8px color-mix(in oklch, var(--ember) 70%, transparent), inset 0 1px 0 oklch(1 0 0 / 0.45);

      &:hover { box-shadow: 0 14px 32px -10px color-mix(in oklch, var(--ember) 80%, transparent), inset 0 1px 0 oklch(1 0 0 / 0.45); }
    }

    &.ghost {
      border: 1px solid var(--border);
      background: var(--surface);
      backdrop-filter: blur(10px);
      -webkit-backdrop-filter: blur(10px);

      &:hover { background: color-mix(in oklch, var(--text) 7%, var(--surface)); }
    }
  }

  .section-title {
    font: 800 clamp(1.8rem, 4vw, 2.6rem)/1.1 var(--display);
    letter-spacing: -0.03em;
  }

  .section-lede { color: var(--muted); font-size: 1.1rem; }

  .grid:has(.card:hover) .card:not(:hover) {
    opacity: 0.6;
    scale: 0.985;
  }

  .card {
    container-type: inline-size;
    height: 100%;
    transition: opacity 0.3s, scale 0.3s;

    & a {
      position: relative;
      display: grid;
      gap: 1rem;
      height: 100%;
      padding: 1.5rem;
      border: 1px solid var(--border);
      border-radius: var(--radius);
      background:
        radial-gradient(28rem circle at var(--x, 50%) var(--y, -20%), color-mix(in oklch, var(--sun) 16%, transparent), transparent 45%),
        var(--surface);
      backdrop-filter: blur(12px);
      -webkit-backdrop-filter: blur(12px);
      text-decoration: none;
      transition: border-color 0.3s, transform 0.3s cubic-bezier(.2, .8, .2, 1), box-shadow 0.3s;

      &:hover {
        border-color: color-mix(in oklch, var(--ember) 45%, var(--border));
        transform: translateY(-4px);
        box-shadow: 0 24px 48px -24px color-mix(in oklch, var(--ember) 40%, transparent);
      }
    }

    & .icon {
      display: grid;
      place-items: center;
      width: 2.75rem;
      height: 2.75rem;
      border-radius: 14px;
      background: linear-gradient(135deg, color-mix(in oklch, var(--sun) 30%, transparent), color-mix(in oklch, var(--rose) 22%, transparent));
      color: light-dark(oklch(0.45 0.13 55), var(--sun));
      box-shadow: inset 0 0 0 1px color-mix(in oklch, var(--ember) 25%, transparent);

      & svg { width: 1.35rem; height: 1.35rem; }
    }

    & h3 {
      display: flex;
      align-items: center;
      justify-content: space-between;
      font-size: 1.1rem;
      font-weight: 650;
      letter-spacing: -0.01em;

      & span {
        color: var(--muted);
        transition: translate 0.2s, color 0.2s;
      }
    }
    & a:hover h3 span { translate: 4px 0; color: var(--ember); }

    & p { color: var(--muted); font-size: 0.95rem; }
  }

  @container (min-width: 26rem) {
    .card a {
      grid-template-columns: auto 1fr;
      align-items: start;
      column-gap: 1.25rem;
    }
  }

  .card .text { display: grid; gap: 0.35rem; }

  footer a {
    color: var(--text);
    text-decoration-color: color-mix(in oklch, var(--text) 30%, transparent);
    text-underline-offset: 3px;

    &:hover { text-decoration-color: var(--ember); }
  }
}

@layer motion {
  @keyframes rise {
    from { opacity: 0; translate: 0 24px; filter: blur(6px); }
  }
  @keyframes drift {
    50% { translate: 4vmax 3vmax; scale: 1.08; }
  }

  .reveal {
    animation: rise 0.9s cubic-bezier(.2, .7, .2, 1) both;
    animation-delay: calc(var(--i, 0) * 110ms);
  }
  .backdrop .blob { animation: drift 18s ease-in-out infinite; }
  .backdrop .blob:nth-child(2) { animation-duration: 22s; animation-direction: reverse; }
  .backdrop .blob:nth-child(3) { animation-duration: 26s; }

  @supports (animation-timeline: view()) {
    .card {
      animation: rise linear both;
      animation-timeline: view();
      animation-range: entry 0% cover 25%;
    }
  }

  @media (prefers-reduced-motion: reduce) {
    *, *::before, *::after {
      animation: none !important;
      transition: none !important;
    }
  }
}
</style>
</head>
"

const body = "<body>
<div class='backdrop' aria-hidden='true'>
  <div class='blob'></div><div class='blob'></div><div class='blob'></div>
  <div class='dots'></div>
  <div class='grain'></div>
</div>

<header class='topbar'>
  <div class='shell'>
    <a class='brand' href='https://tryhowdy.dev' aria-label='Howdy'><span class='logo'></span></a>
    <nav class='nav' aria-label='Howdy'>
      <a href='"
  <> docs
  <> "'>Docs</a>
      <a href='https://hexdocs.pm/howdy'>API</a>
      <a href='https://github.com/howdy-gleam/howdy'>GitHub</a>
    </nav>
  </div>
</header>

<main>
  <section class='shell features' aria-labelledby='features-title'>
    <header class='reveal'>
      <h1 class='section-title' id='features-title'>Everything you need to ship</h1>
      <p class='section-lede'>Batteries included, on the rock-solid Erlang VM.</p>
      <div class='actions'>
        <a class='button primary' href='"
  <> docs
  <> "/guides/getting-started'>Get started <span class='arrow' aria-hidden='true'>→</span></a>
        <a class='button ghost' href='"
  <> docs
  <> "/controllers/router'>Add your first route</a>
      </div>
    </header>
    <ul class='grid'>
      <li class='card'><a href='"
  <> docs
  <> "/controllers/router'>
        <span class='icon' aria-hidden='true'><svg viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'><circle cx='6' cy='19' r='3'/><path d='M9 19h8.5a3.5 3.5 0 0 0 0-7h-11a3.5 3.5 0 0 1 0-7H15'/><circle cx='18' cy='5' r='3'/></svg></span>
        <div class='text'><h3>Controllers &amp; routing <span aria-hidden='true'>→</span></h3>
        <p>Group routes under a prefix, guard them, and read typed path parameters.</p></div>
      </a></li>
      <li class='card'><a href='"
  <> docs
  <> "/middleware/overview'>
        <span class='icon' aria-hidden='true'><svg viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'><path d='m12 2 9 5-9 5-9-5 9-5Z'/><path d='m3 12 9 5 9-5'/><path d='m3 17 9 5 9-5'/></svg></span>
        <div class='text'><h3>Middleware <span aria-hidden='true'>→</span></h3>
        <p>CORS, CSRF, rate limits and logging, layered in the order you add them.</p></div>
      </a></li>
      <li class='card'><a href='"
  <> docs
  <> "/controllers/websockets'>
        <span class='icon' aria-hidden='true'><svg viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'><path d='M13 2 3 14h9l-1 8 10-12h-9l1-8Z'/></svg></span>
        <div class='text'><h3>Real time <span aria-hidden='true'>→</span></h3>
        <p>WebSockets, server-sent events and presence, built on lightweight processes.</p></div>
      </a></li>
      <li class='card'><a href='"
  <> docs
  <> "/guides/health-checks'>
        <span class='icon' aria-hidden='true'><svg viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'><path d='M22 12h-4l-3 9L9 3l-3 9H2'/></svg></span>
        <div class='text'><h3>Health checks <span aria-hidden='true'>→</span></h3>
        <p>Answer load balancers at <code>/up</code>, with checks for your database.</p></div>
      </a></li>
      <li class='card'><a href='"
  <> docs
  <> "/guides/testing'>
        <span class='icon' aria-hidden='true'><svg viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'><path d='M9 11l3 3L22 4'/><path d='M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11'/></svg></span>
        <div class='text'><h3>Testing <span aria-hidden='true'>→</span></h3>
        <p>Send requests straight to your app from your tests, no server needed.</p></div>
      </a></li>
      <li class='card'><a href='"
  <> docs
  <> "/guides/deployment'>
        <span class='icon' aria-hidden='true'><svg viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'><path d='M4.5 16.5c-1.5 1.26-2 5-2 5s3.74-.5 5-2c.71-.84.7-2.13-.09-2.91a2.18 2.18 0 0 0-2.91-.09Z'/><path d='m12 15-3-3a22 22 0 0 1 2-3.95A12.88 12.88 0 0 1 22 2c0 2.72-.78 7.5-6 11a22.35 22.35 0 0 1-4 2Z'/><path d='M9 12H4s.55-3.03 2-4c1.62-1.08 5 0 5 0'/><path d='M12 15v5s3.03-.55 4-2c1.08-1.62 0-5 0-5'/></svg></span>
        <div class='text'><h3>Deployment <span aria-hidden='true'>→</span></h3>
        <p>Supervision trees and graceful shutdown, ready for production.</p></div>
      </a></li>
    </ul>
  </section>
</main>

<footer>
  <div class='shell'>
    <span>Built with <a href='https://gleam.run'>Gleam</a>, running on the <a href='https://www.erlang.org'>BEAM</a>.</span>
    <span>Replace this page with your own route for <code>/</code>.</span>
  </div>
</footer>

<script>
  for (const card of document.querySelectorAll('.card a')) {
    card.addEventListener('pointermove', (event) => {
      const box = card.getBoundingClientRect();
      card.style.setProperty('--x', event.clientX - box.left + 'px');
      card.style.setProperty('--y', event.clientY - box.top + 'px');
    });
  }
</script>
</body>
</html>
"
