import { defineConfig } from 'vite'
import inertia from '@inertiajs/vite'
import react from '@vitejs/plugin-react'
import fs from 'node:fs'

function howdy({ input, hotFile = 'priv/hot', outDir = 'priv/static/build', ssrOutDir = 'priv/ssr', base = '/build/', port = 5173 }) {
  return {
    name: 'howdy',
    config: (_, { command, isSsrBuild }) => ({
      base: command === 'build' ? base : '/',
      server: { port, strictPort: true, origin: `http://localhost:${port}` },
      build: isSsrBuild
        ? { outDir: ssrOutDir, emptyOutDir: true }
        : { manifest: true, outDir, emptyOutDir: true, rollupOptions: { input } },
      ...(isSsrBuild ? { ssr: { noExternal: true } } : {}),
    }),
    configureServer(server) {
      server.httpServer?.once('listening', () => fs.writeFileSync(hotFile, `http://localhost:${port}`))
      process.on('exit', () => fs.rmSync(hotFile, { force: true }))
      process.on('SIGINT', () => process.exit())
      process.on('SIGTERM', () => process.exit())
    },
  }
}

export default defineConfig({
  plugins: [howdy({ input: 'assets/app.tsx' }), inertia({ ssr: 'assets/app.tsx' }), react()],
})
