import type { Plugin } from 'vite'

export interface HowdyOptions {
  /** The entry file, such as `assets/app.tsx`. */
  input: string | string[]
  /** Where the dev server's URL is written while `vite` runs. `priv/hot` by default. */
  hotFile?: string
  /** Where `vite build` writes the assets. `priv/static/build` by default. */
  outDir?: string
  /** Where `vite build --ssr` writes the server renderer. `priv/ssr` by default. */
  ssrOutDir?: string
  /** The URL the built assets are served at. `/build/` by default. */
  base?: string
  /** The dev server's port. 5173 by default. */
  port?: number
  /**
   * The Gleam module that writes the typed pages' TypeScript with
   * `howdy/inertia/typed`, such as `app/inertia_types`. While `vite` runs,
   * it is run at the start and whenever a `.gleam` file under `src/`
   * changes.
   */
  types?: string
}

export default function howdy(options: HowdyOptions): Plugin
