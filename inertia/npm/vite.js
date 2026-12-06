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
//
// With `types`, the Gleam module that writes the typed pages' TypeScript
// (see howdy/inertia/typed), it also runs that module when `vite` starts
// and whenever a .gleam file under src/ changes, so the types follow the
// declarations as you work.

import { spawn as spawnProcess } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'

const defaults = {
  hotFile: 'priv/hot',
  outDir: 'priv/static/build',
  ssrOutDir: 'priv/ssr',
  base: '/build/',
  port: 5173,
}

// `internals` lets the tests stand in for running gleam.
export default function howdy(options, internals = {}) {
  const { input, hotFile, outDir, ssrOutDir, base, port, types } = { ...defaults, ...options }
  if (!input) throw new Error('@howdy/inertia/vite: give the entry file, as howdy({ input: "assets/app.tsx" })')
  const spawn = internals.spawn ?? spawnProcess
  const delay = internals.delay ?? 150
  let hotPath
  let root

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
      root = config.root
      hotPath = path.resolve(root, hotFile)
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
      if (types) watchTypes(server)
    },
  }

  // Run the types module now and after .gleam changes under src/. A change
  // while it runs queues one more run, so the last change is never missed.
  function watchTypes(server) {
    const logger = server.config?.logger ?? console
    const src = path.join(root, 'src') + path.sep
    let running = false
    let queued = false
    let timer

    const run = () => {
      if (running) {
        queued = true
        return
      }
      running = true
      let output = ''
      const child = spawn('gleam', ['run', '-m', types], { cwd: root })
      child.stdout?.on('data', (chunk) => (output += chunk))
      child.stderr?.on('data', (chunk) => (output += chunk))
      child.on('error', (error) => logger.error(`[howdy] could not run gleam: ${error.message}`))
      child.on('close', (code) => {
        running = false
        if (code === 0) {
          const wrote = output.split('\n').find((line) => line.trim().startsWith('wrote'))
          if (wrote) logger.info(`[howdy] types ${wrote.trim()}`)
        } else {
          logger.error(`[howdy] gleam run -m ${types} failed:\n${output.trim()}`)
        }
        if (queued) {
          queued = false
          run()
        }
      })
    }

    const changed = (file) => {
      if (!file.endsWith('.gleam') || !path.resolve(root, file).startsWith(src)) return
      clearTimeout(timer)
      timer = setTimeout(run, delay)
    }
    server.watcher?.on('change', changed)
    server.watcher?.on('add', changed)
    server.watcher?.on('unlink', changed)
    run()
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
