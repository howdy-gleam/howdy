import { defineConfig } from 'vite'
import howdy from '@howdy/inertia/vite'
import inertia from '@inertiajs/vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [howdy({ input: 'assets/app.tsx', types: 'howdy_inertia_example/inertia_types' }), inertia({ ssr: 'assets/app.tsx' }), react()],
})
