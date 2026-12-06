# @howdy/inertia

The browser side of [howdy_inertia](https://github.com/howdy-gleam/howdy/blob/v1.0.1/inertia/README.md), for
[Inertia.js](https://inertiajs.com) apps with a Gleam backend: a Vite
plugin, and the transport for live props.

```sh
npm install --save-dev @howdy/inertia
```

`gleam run -m howdy/inertia/init react` (or `vue`, or `svelte`) sets all
of this up.

## The Vite plugin

```js
// vite.config.js
import { defineConfig } from 'vite'
import howdy from '@howdy/inertia/vite'
import inertia from '@inertiajs/vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [howdy({ input: 'assets/app.tsx' }), inertia({ ssr: 'assets/app.tsx' }), react()],
})
```

It builds the assets into `priv/static/build` with a manifest, builds the
server-side renderer into `priv/ssr` as one file that runs without
`node_modules`, and writes the dev server's address to `priv/hot` while
`vite` runs, which is how the Gleam app knows to load from it. Options:

| Option      | Default             |
|-------------|---------------------|
| `input`     | required            |
| `hotFile`   | `priv/hot`          |
| `outDir`    | `priv/static/build` |
| `ssrOutDir` | `priv/ssr`          |
| `base`      | `/build/`           |
| `port`      | `5173`              |
| `types`     | none                |

Change one here and in the Gleam configuration together.

`types` names the Gleam module that writes the typed pages' TypeScript
with `howdy/inertia/typed`, such as `'app/inertia_types'`. While `vite`
runs, the plugin runs it at the start and after each change to a `.gleam`
file under `src/`, so the types follow the declarations; compile errors
show in Vite's log.

## Live props

```js
import { createInertiaApp } from '@inertiajs/react'
import { howdyLive } from '@howdy/inertia'

createInertiaApp({ pages: './Pages', live: howdyLive() })
```

It talks to the socket `live.socket` (or `live.socket_as`, for presence
channels) from `howdy/inertia/live` serves, at `/inertia/live` unless given
another path. It connects on the first live prop and reconnects by itself.

On a presence channel, the `MemberJoined` and `MemberLeft` events carry
who came or went as `members`, for a page that wants to say so:

```js
router.on('live', (event) => {
  if (event.detail.event === 'MemberJoined') {
    toast(`${event.detail.payload.members[0].name} joined`)
  }
})
```
