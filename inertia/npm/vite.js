// The Vite side of howdy_inertia. It builds the assets where the Gleam app
// looks for them and, while `vite` runs, tells the app where the dev server
// is by writing the hot file.
//
//   import howdy from '@howdy/inertia/vite'
//   import inertia from '@inertiajs/vite'
//   import react from '@vitejs/plugin-react'
//
//   export default defineConfig({
//     plugins: [howdy({ input: 'assets/app.tsx' }), inertia(), react()],
//   })
//
// The defaults match howdy_inertia's: change one here and in the Gleam
// config together (`inertia.build`, `inertia.hot_file`).

import fs from 'node:fs'
import path from 'node:path'

const defaults = {
  hotFile: 'priv/hot',
  outDir: 'priv/static/build',
  ssrOutDir: 'priv/ssr',
  base: '/build/',
  port: 5173,
}

export default function howdy(options) {
  const { input, hotFile, outDir, ssrOutDir, base, port } = { ...defaults, ...options }
  if (!input) throw new Error('@howdy/inertia/vite: give the entry file, as howdy({ input: "assets/app.tsx" })')
  let hotPath

  return {
    name: 'howdy',
    config(_, { command, isSsrBuild }) {
      const build = isSsrBuild
        ? { outDir: ssrOutDir, emptyOutDir: true }
        : { manifest: true, outDir, emptyOutDir: true, rollupOptions: { input } }
      return {
        base: command === 'build' ? base : '/',
        server: { port, strictPort: true, origin: `http://localhost:${port}` },
        build,
        // The renderer runs on its own, with no node_modules beside it.
        ...(isSsrBuild ? { ssr: { noExternal: true } } : {}),
      }
    },
    configResolved(config) {
      hotPath = path.resolve(config.root, hotFile)
    },
    configureServer(server) {
      server.httpServer?.once('listening', () => {
        const address = server.httpServer.address()
        const actual = typeof address === 'object' && address ? address.port : port
        fs.mkdirSync(path.dirname(hotPath), { recursive: true })
        fs.writeFileSync(hotPath, `http://localhost:${actual}`)
      })
      server.httpServer?.once('close', removeHotFile)
      watchExit()
    },
  }

  function removeHotFile() {
    if (hotPath) fs.rmSync(hotPath, { force: true })
  }

  // Remove the hot file however vite stops, so the app goes back to the
  // built assets. Registered once, as vite restarts the server on config
  // changes.
  function watchExit() {
    if (watchExit.done) return
    watchExit.done = true
    process.on('exit', removeHotFile)
    for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.on(signal, () => process.exit())
  }
}
