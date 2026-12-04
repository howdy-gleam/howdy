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
