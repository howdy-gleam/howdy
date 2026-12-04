//// Set up the frontend of a howdy app for Inertia: run it in the project,
//// with the framework to use.
////
//// ```sh
//// gleam run -m howdy/inertia/init react     # or vue, or svelte
//// ```
////
//// It writes `package.json`, `vite.config.js`, a `tsconfig.json`, the entry
//// file, a `Home` page and an `Error` page under `assets/`, and adds what Vite builds to
//// `.gitignore`. Files that already exist are left alone. It then prints
//// the Gleam to add to the app.

import argv
import gleam/io
import gleam/list
import gleam/string
import simplifile

pub fn main() -> Nil {
  case argv.load().arguments {
    [name] ->
      case framework(name) {
        Ok(framework) -> init(framework)
        Error(Nil) -> usage()
      }
    _ -> usage()
  }
}

fn usage() -> Nil {
  io.println_error(
    "Usage: gleam run -m howdy/inertia/init <react | vue | svelte>",
  )
  halt(1)
}

@external(erlang, "erlang", "halt")
fn halt(status: Int) -> Nil

type Framework {
  React
  Vue
  Svelte
}

fn framework(name: String) -> Result(Framework, Nil) {
  case string.lowercase(name) {
    "react" -> Ok(React)
    "vue" -> Ok(Vue)
    "svelte" -> Ok(Svelte)
    _ -> Error(Nil)
  }
}

fn init(framework: Framework) -> Nil {
  let entry = entry(framework)
  [
    #("package.json", package_json(framework)),
    #("vite.config.js", vite_config(framework, entry)),
    #("tsconfig.json", tsconfig(framework)),
    #(entry, app(framework)),
    #(home_path(framework), home(framework)),
    #(error_path(framework), error_page(framework)),
  ]
  |> list.each(fn(file) { write_new(file.0, file.1) })
  ignore(["/node_modules/", "/priv/hot", "/priv/static/build/", "/priv/ssr/"])
  io.println(next_steps(framework, entry))
}

fn write_new(path: String, content: String) -> Nil {
  case simplifile.is_file(path) {
    Ok(True) -> io.println("  exists   " <> path <> ", left as it is")
    _ -> {
      let directory = case string.split(path, "/") |> list.reverse {
        [_, ..parents] -> parents |> list.reverse |> string.join("/")
        [] -> ""
      }
      let assert Ok(_) = case directory {
        "" -> Ok(Nil)
        directory -> simplifile.create_directory_all(directory)
      }
      let assert Ok(_) = simplifile.write(path, content)
      io.println("  created  " <> path)
    }
  }
}

/// Add the lines `.gitignore` lacks.
fn ignore(lines: List(String)) -> Nil {
  let existing = case simplifile.read(".gitignore") {
    Ok(text) -> text
    Error(_) -> ""
  }
  let present = string.split(existing, "\n") |> list.map(string.trim)
  case list.filter(lines, fn(line) { !list.contains(present, line) }) {
    [] -> Nil
    missing -> {
      let separator = case existing == "" || string.ends_with(existing, "\n") {
        True -> ""
        False -> "\n"
      }
      let assert Ok(_) =
        simplifile.append(
          ".gitignore",
          separator <> string.join(missing, "\n") <> "\n",
        )
      io.println("  updated  .gitignore")
    }
  }
}

// -- What it writes ----------------------------------------------------------

fn entry(framework: Framework) -> String {
  case framework {
    React -> "assets/app.tsx"
    Vue | Svelte -> "assets/app.ts"
  }
}

fn home_path(framework: Framework) -> String {
  case framework {
    React -> "assets/Pages/Home.tsx"
    Vue -> "assets/Pages/Home.vue"
    Svelte -> "assets/Pages/Home.svelte"
  }
}

fn package_json(framework: Framework) -> String {
  let dependencies = case framework {
    React -> [
      #("@inertiajs/react", "^3.11.0"),
      #("@vitejs/plugin-react", "^6.0.0"),
      #("@types/react", "^19.2.0"),
      #("@types/react-dom", "^19.2.0"),
      #("react", "^19.2.0"),
      #("react-dom", "^19.2.0"),
    ]
    Vue -> [
      #("@inertiajs/vue3", "^3.11.0"),
      #("@vitejs/plugin-vue", "^6.0.0"),
      #("vue", "^3.5.0"),
    ]
    Svelte -> [
      #("@inertiajs/svelte", "^3.11.0"),
      #("@sveltejs/vite-plugin-svelte", "^7.0.0"),
      #("svelte", "^5.46.4"),
    ]
  }
  let dependencies =
    [
      #("@howdy/inertia", "^1.0.0"),
      #("@inertiajs/vite", "^3.11.0"),
      #("vite", "^8.0.0"),
      ..dependencies
    ]
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
    |> list.map(fn(pair) { "    \"" <> pair.0 <> "\": \"" <> pair.1 <> "\"" })
    |> string.join(",\n")
  "{
  \"private\": true,
  \"type\": \"module\",
  \"scripts\": {
    \"dev\": \"vite\",
    \"build\": \"vite build && vite build --ssr\",
    \"ssr\": \"node priv/ssr/app.js\"
  },
  \"devDependencies\": {
" <> dependencies <> "
  }
}
"
}

fn vite_config(framework: Framework, entry: String) -> String {
  let #(import_line, plugin) = case framework {
    React -> #("import react from '@vitejs/plugin-react'", "react()")
    Vue -> #("import vue from '@vitejs/plugin-vue'", "vue()")
    Svelte -> #(
      "import { svelte } from '@sveltejs/vite-plugin-svelte'",
      "svelte()",
    )
  }
  "import { defineConfig } from 'vite'
import howdy from '@howdy/inertia/vite'
import inertia from '@inertiajs/vite'
" <> import_line <> "

export default defineConfig({
  plugins: [howdy({ input: '" <> entry <> "' }), inertia({ ssr: '" <> entry <> "' }), " <> plugin <> "],
})
"
}

fn tsconfig(framework: Framework) -> String {
  let jsx = case framework {
    React -> "\n    \"jsx\": \"react-jsx\","
    Vue | Svelte -> ""
  }
  "{
  \"compilerOptions\": {
    \"target\": \"ES2022\",
    \"module\": \"ESNext\",
    \"moduleResolution\": \"bundler\"," <> jsx <> "
    \"strict\": true,
    \"skipLibCheck\": true,
    \"noEmit\": true,
    \"types\": [\"vite/client\"]
  },
  \"include\": [\"assets\"]
}
"
}

fn app(framework: Framework) -> String {
  let package = case framework {
    React -> "@inertiajs/react"
    Vue -> "@inertiajs/vue3"
    Svelte -> "@inertiajs/svelte"
  }
  "import { createInertiaApp } from '" <> package <> "'
import { howdyLive } from '@howdy/inertia'

// Pages are the components under ./Pages, by name: inertia.render(ctx,
// \"Home\", ...) shows Pages/Home. howdyLive() serves live props; it
// connects only once a page has one.
createInertiaApp({ pages: './Pages', live: howdyLive() })
"
}

fn home(framework: Framework) -> String {
  case framework {
    React ->
      "import { Head } from '@inertiajs/react'
import { useState } from 'react'

export default function Home({ greeting }: { greeting: string }) {
  const [count, setCount] = useState(0)
  return (
    <>
      <Head title=\"Home\" />
      <h1>{greeting}</h1>
      <button onClick={() => setCount(count + 1)}>Clicked {count} times</button>
    </>
  )
}
"
    Vue ->
      "<script setup lang=\"ts\">
import { Head } from '@inertiajs/vue3'
import { ref } from 'vue'

defineProps<{ greeting: string }>()
const count = ref(0)
</script>

<template>
  <Head title=\"Home\" />
  <h1>{{ greeting }}</h1>
  <button @click=\"count++\">Clicked {{ count }} times</button>
</template>
"
    Svelte ->
      "<script lang=\"ts\">
  let { greeting }: { greeting: string } = $props()
  let count = $state(0)
</script>

<svelte:head>
  <title>Home</title>
</svelte:head>

<h1>{greeting}</h1>
<button onclick={() => count++}>Clicked {count} times</button>
"
  }
}

fn error_path(framework: Framework) -> String {
  case framework {
    React -> "assets/Pages/Error.tsx"
    Vue -> "assets/Pages/Error.vue"
    Svelte -> "assets/Pages/Error.svelte"
  }
}

/// The page `inertia.error_page("Error")` shows when a visit fails.
fn error_page(framework: Framework) -> String {
  case framework {
    React ->
      "import { Head } from '@inertiajs/react'

const titles: Record<number, string> = {
  403: 'Not allowed',
  404: 'Page not found',
  429: 'Too many requests',
  503: 'Back soon',
}

export default function Error({ status }: { status: number }) {
  const title = titles[status] ?? 'Something went wrong'
  return (
    <>
      <Head title={title} />
      <h1>{title}</h1>
      <p>Error {status}</p>
    </>
  )
}
"
    Vue ->
      "<script setup lang=\"ts\">
import { Head } from '@inertiajs/vue3'
import { computed } from 'vue'

const props = defineProps<{ status: number }>()
const titles: Record<number, string> = {
  403: 'Not allowed',
  404: 'Page not found',
  429: 'Too many requests',
  503: 'Back soon',
}
const title = computed(() => titles[props.status] ?? 'Something went wrong')
</script>

<template>
  <Head :title=\"title\" />
  <h1>{{ title }}</h1>
  <p>Error {{ status }}</p>
</template>
"
    Svelte ->
      "<script lang=\"ts\">
  let { status }: { status: number } = $props()
  const titles: Record<number, string> = {
    403: 'Not allowed',
    404: 'Page not found',
    429: 'Too many requests',
    503: 'Back soon',
  }
  let title = $derived(titles[status] ?? 'Something went wrong')
</script>

<svelte:head>
  <title>{title}</title>
</svelte:head>

<h1>{title}</h1>
<p>Error {status}</p>
"
  }
}

fn next_steps(framework: Framework, entry: String) -> String {
  let name = case framework {
    React -> "React"
    Vue -> "Vue"
    Svelte -> "Svelte"
  }
  "
Next, install the packages:

  npm install

and serve the pages from the app:

  import howdy/inertia
  import howdy/static

  let pages =
    inertia.new(inertia." <> name <> ", entry: \"" <> entry <> "\")
    |> inertia.error_page(\"Error\")

  howdy.new()
  |> howdy.middleware(inertia.middleware(pages))
  |> howdy.controller(static.serve(at: \"/build\", from: \"priv/static/build\"))
  |> howdy.controller(
    controller.new(\"/\")
    |> controller.get(\"/\", fn(ctx) {
      inertia.render(ctx, \"Home\", [#(\"greeting\", json.string(\"Howdy\"))])
    }),
  )
  |> howdy.not_found(fn(ctx) { controller.status(ctx, 404) })

Then run `npx vite` and `gleam run` side by side. For a release, run
`npm run build`; add `|> inertia.ssr` to render pages on the server, with
`npm run ssr` running beside the app.
"
}
