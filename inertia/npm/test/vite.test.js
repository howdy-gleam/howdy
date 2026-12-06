import { test } from 'node:test'
import assert from 'node:assert/strict'
import { EventEmitter } from 'node:events'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import howdy from '../vite.js'

test('needs an entry', () => {
  assert.throws(() => howdy({}), /give the entry file/)
})

test('builds the assets where howdy_inertia looks for them', () => {
  const config = howdy({ input: 'assets/app.tsx' }).config({}, { command: 'build', isSsrBuild: false })
  assert.equal(config.base, '/build/')
  assert.deepEqual(config.build, {
    manifest: true,
    outDir: 'priv/static/build',
    emptyOutDir: true,
    rollupOptions: { input: 'assets/app.tsx' },
  })
  assert.equal(config.ssr, undefined)
})

test('builds the renderer as one file into priv/ssr', () => {
  const config = howdy({ input: 'assets/app.tsx' }).config({}, { command: 'build', isSsrBuild: true })
  assert.deepEqual(config.build, { outDir: 'priv/ssr', emptyOutDir: true })
  assert.deepEqual(config.ssr, { noExternal: true })
})

test('serves from the root on a fixed port in development', () => {
  const config = howdy({ input: 'assets/app.tsx', port: 5180 }).config({}, { command: 'serve' })
  assert.equal(config.base, '/')
  assert.deepEqual(config.server, { port: 5180, strictPort: true, origin: 'http://localhost:5180' })
})

test('writes the hot file while the dev server listens, and removes it on close', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'howdy-vite-'))
  try {
    const plugin = howdy({ input: 'assets/app.tsx' })
    plugin.configResolved({ root })
    const httpServer = Object.assign(new EventEmitter(), { address: () => ({ port: 5199 }) })
    plugin.configureServer({ httpServer })
    const hot = path.join(root, 'priv', 'hot')
    assert.equal(fs.existsSync(hot), false)

    httpServer.emit('listening')
    assert.equal(fs.readFileSync(hot, 'utf8'), 'http://localhost:5199')

    httpServer.emit('close')
    assert.equal(fs.existsSync(hot), false)
  } finally {
    fs.rmSync(root, { recursive: true, force: true })
  }
})

// A stand-in for `gleam run`: records each run and finishes when told to.
function fakeGleam() {
  const runs = []
  const spawn = (command, args, options) => {
    const child = Object.assign(new EventEmitter(), { stdout: new EventEmitter(), stderr: new EventEmitter() })
    runs.push({ command, args, options, child })
    return child
  }
  const finish = (index, code, output = '') => {
    runs[index].child.stdout.emit('data', output)
    runs[index].child.emit('close', code)
  }
  return { runs, spawn, finish }
}

function devServer() {
  const logged = []
  const logger = { info: (text) => logged.push(['info', text]), error: (text) => logged.push(['error', text]) }
  return { watcher: new EventEmitter(), config: { logger }, logged }
}

const tick = (ms = 20) => new Promise((resolve) => setTimeout(resolve, ms))

test('writes the types at the start and after Gleam source changes', async () => {
  const gleam = fakeGleam()
  const plugin = howdy({ input: 'assets/app.tsx', types: 'app/inertia_types' }, { spawn: gleam.spawn, delay: 5 })
  plugin.configResolved({ root: '/app' })
  const server = devServer()
  plugin.configureServer(server)

  assert.equal(gleam.runs.length, 1)
  assert.equal(gleam.runs[0].command, 'gleam')
  assert.deepEqual(gleam.runs[0].args, ['run', '-m', 'app/inertia_types'])
  assert.equal(gleam.runs[0].options.cwd, '/app')
  gleam.finish(0, 0, '  wrote  assets/types/inertia.d.ts\n')
  assert.deepEqual(server.logged, [['info', '[howdy] types wrote  assets/types/inertia.d.ts']])

  // Only .gleam files under src/ count.
  server.watcher.emit('change', '/app/assets/app.tsx')
  server.watcher.emit('change', '/app/build/packages/howdy/src/howdy.gleam')
  server.watcher.emit('change', '/app/test/app_test.gleam')
  await tick()
  assert.equal(gleam.runs.length, 1)

  // A burst of changes is one run.
  server.watcher.emit('change', '/app/src/app/pages.gleam')
  server.watcher.emit('add', '/app/src/app/more.gleam')
  await tick()
  assert.equal(gleam.runs.length, 2)
  gleam.finish(1, 0, '  unchanged  assets/types/inertia.d.ts\n')
  assert.equal(server.logged.length, 1, 'nothing logged when unchanged')
})

test('a change while the types are written runs again once it finishes', async () => {
  const gleam = fakeGleam()
  const plugin = howdy({ input: 'assets/app.tsx', types: 'app/inertia_types' }, { spawn: gleam.spawn, delay: 5 })
  plugin.configResolved({ root: '/app' })
  const server = devServer()
  plugin.configureServer(server)
  // The first run is still going when a file changes.
  server.watcher.emit('change', '/app/src/app/pages.gleam')
  await tick()
  assert.equal(gleam.runs.length, 1, 'waits for the run in progress')
  gleam.finish(0, 0)
  assert.equal(gleam.runs.length, 2, 'then runs again')
})

test('shows why writing the types failed', () => {
  const gleam = fakeGleam()
  const plugin = howdy({ input: 'assets/app.tsx', types: 'app/inertia_types' }, { spawn: gleam.spawn })
  plugin.configResolved({ root: '/app' })
  const server = devServer()
  plugin.configureServer(server)
  gleam.finish(0, 1, 'error: Unknown variable\n')
  assert.equal(server.logged[0][0], 'error')
  assert.match(server.logged[0][1], /gleam run -m app\/inertia_types failed:\nerror: Unknown variable/)
})

test('does not run anything without types', () => {
  const gleam = fakeGleam()
  const plugin = howdy({ input: 'assets/app.tsx' }, { spawn: gleam.spawn })
  plugin.configResolved({ root: '/app' })
  plugin.configureServer(devServer())
  assert.equal(gleam.runs.length, 0)
})
