# Inertia example

React pages served by `howdy_inertia`: routing, controllers and validation
stay in Gleam, the way a Laravel app with Inertia works.

```sh
npm install
npx vite &      # the Vite dev server, which also renders pages on the server
gleam run
```

It listens on 127.0.0.1:8794. Open <http://localhost:8794>.

- **Home** is rendered on the server, then React takes it over; the button
  only counts once it has. The contact count is a deferred prop, loaded
  after the page.
- **Feed** loads the next twenty posts as you scroll, with Inertia's
  `InfiniteScroll` and `inertia.scroll`.
- **Order** has a live status. Open it in two tabs and change it in one:
  the other updates without a reload, over the WebSocket at
  `/inertia/live`. It is a presence channel, so the page also lists who
  is viewing the order; open it in another browser to see a second guest
  join and leave.
- **Contacts** posts a form with `useForm`. Leave it empty to see the
  errors, which `inertia.with_errors` sends back; fill it in to see the
  flash message.
- The contacts list and the shared `app` prop are **typed**: declared with
  schemas in `src/howdy_inertia_example/pages.gleam`, sent with
  `howdy/inertia/typed`, and typed in React by `assets/types/inertia.d.ts`,
  which `gleam run -m howdy_inertia_example/inertia_types` writes; `npx
  vite` rewrites it as the declarations change. `npm run typecheck` checks
  the pages against it.

To run it as a release would, with the built assets and the server
renderer:

```sh
npm run build   # vite build && vite build --ssr
npm run ssr &   # node priv/ssr/app.js, on :13714
gleam run
```

`/up/ssr` reports whether the renderer is reachable. Pages still work when
it is not: they are rendered in the browser instead.

The data lives in memory and starts fresh on each run.

## Tests

`gleam test` sends requests through the app without a server.
`browser_test/run.mjs` drives the pages in headless Chromium, against the
release setup above:

```sh
node browser_test/run.mjs [filter]
```
