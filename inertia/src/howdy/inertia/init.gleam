//// Set up the frontend of a howdy app for Inertia: run it in the project,
//// with the framework to use.
////
//// ```sh
//// gleam run -m howdy/inertia/init react     # or vue, or svelte
//// gleam run -m howdy/inertia/init react --typed
//// ```
////
//// It writes `package.json`, `vite.config.js`, a `tsconfig.json`, the entry
//// file, a `Home` page and an `Error` page under `assets/`, and adds what Vite builds to
//// `.gitignore`. Files that already exist are left alone. It then prints
//// the Gleam to add to the app.
////
//// With `--typed`, the `Home` page's props are typed with
//// `howdy/inertia/typed`: it also writes `src/<app>/pages.gleam` declaring
//// them, `src/<app>/inertia_types.gleam` writing their TypeScript, the
//// first `assets/types/inertia.d.ts`, and a `typecheck` script.

import argv
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import howdy/inertia/typed
import howdy/schema
import simplifile

pub fn main() -> Nil {
  let arguments = argv.load().arguments
  let typed = list.contains(arguments, "--typed")
  case list.filter(arguments, fn(argument) { argument != "--typed" }) {
    [name] ->
      case framework(name), typed {
        Ok(framework), False -> init(framework, None)
        Ok(framework), True ->
          case app_name() {
            Ok(app) -> init(framework, Some(app))
            Error(Nil) -> {
              io.println_error(
                "--typed needs the app's gleam.toml, to name its modules: run init in the project",
              )
              halt(1)
            }
          }
        Error(Nil), _ -> usage()
      }
    _ -> usage()
  }
}

fn usage() -> Nil {
  io.println_error(
    "Usage: gleam run -m howdy/inertia/init <react | vue | svelte> [--typed]",
  )
  halt(1)
}

/// The `name` in `gleam.toml`.
fn app_name() -> Result(String, Nil) {
  use text <- result.try(
    simplifile.read("gleam.toml") |> result.replace_error(Nil),
  )
  string.split(text, "\n")
  |> list.find_map(fn(line) {
    case string.trim(line) {
      "name" <> rest ->
        case string.trim(rest) {
          "=" <> value ->
            case string.trim(value) {
              "\"" <> quoted ->
                string.split_once(quoted, "\"")
                |> result.map(fn(pair) { pair.0 })
              _ -> Error(Nil)
            }
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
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

/// `app` is the app's name when the props are typed.
fn init(framework: Framework, app: Option(String)) -> Nil {
  let entry = entry(framework)
  let typed = option.is_some(app)
  let typed_files = case app {
    None -> []
    Some(app) -> [
      #("src/" <> app <> "/pages.gleam", pages_module()),
      #("src/" <> app <> "/inertia_types.gleam", types_module(app)),
      #("assets/types/inertia.d.ts", home_types()),
    ]
  }
  [
    #("package.json", package_json(framework, typed)),
    #("vite.config.js", vite_config(framework, entry, app)),
    #("tsconfig.json", tsconfig(framework)),
    #(entry, entry_file(framework)),
    #(home_path(framework), home(framework, typed)),
    #(error_path(framework), error_page(framework)),
    ..typed_files
  ]
  |> list.each(fn(file) { write_new(file.0, file.1) })
  ignore(["/node_modules/", "/priv/hot", "/priv/static/build/", "/priv/ssr/"])
  io.println(next_steps(framework, entry, app))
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

fn package_json(framework: Framework, typed: Bool) -> String {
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
  // What checks the pages against the written types, for `--typed`.
  let #(checker, typecheck) = case typed, framework {
    False, _ -> #([], "")
    True, React -> #([#("typescript", "^5.9.3")], "tsc --noEmit")
    True, Vue -> #(
      [#("typescript", "^5.9.3"), #("vue-tsc", "^3.4.0")],
      "vue-tsc --noEmit",
    )
    True, Svelte -> #(
      [#("typescript", "^5.9.3"), #("svelte-check", "^4.7.9")],
      "svelte-check",
    )
  }
  let typecheck = case typecheck {
    "" -> ""
    command -> ",\n    \"typecheck\": \"" <> command <> "\""
  }
  let dependencies =
    [
      #("@howdy/inertia", "^1.0.0"),
      #("@inertiajs/vite", "^3.11.0"),
      #("vite", "^8.0.0"),
      ..list.append(dependencies, checker)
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
    \"ssr\": \"node priv/ssr/app.js\"" <> typecheck <> "
  },
  \"devDependencies\": {
" <> dependencies <> "
  }
}
"
}

fn vite_config(
  framework: Framework,
  entry: String,
  app: Option(String),
) -> String {
  // With typed props, vite rewrites the types as the declarations change.
  let types = case app {
    Some(app) -> ", types: '" <> app <> "/inertia_types'"
    None -> ""
  }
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
  plugins: [howdy({ input: '" <> entry <> "'" <> types <> " }), inertia({ ssr: '" <> entry <> "' }), " <> plugin <> "],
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

fn entry_file(framework: Framework) -> String {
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

/// The first page; with typed props, its props type comes from the written
/// types.
fn home(framework: Framework, typed: Bool) -> String {
  let page = untyped_home(framework)
  case typed, framework {
    False, _ -> page
    True, React ->
      page
      |> string.replace(
        "import { useState } from 'react'\n",
        "import { useState } from 'react'\nimport type { HomeProps } from '../types/inertia'\n",
      )
      |> string.replace(
        "{ greeting }: { greeting: string }",
        "{ greeting }: HomeProps",
      )
    True, Vue ->
      page
      |> string.replace(
        "import { ref } from 'vue'\n",
        "import { ref } from 'vue'\nimport type { HomeProps } from '../types/inertia'\n",
      )
      |> string.replace(
        "defineProps<{ greeting: string }>()",
        "defineProps<HomeProps>()",
      )
    True, Svelte ->
      page
      |> string.replace(
        "<script lang=\"ts\">\n",
        "<script lang=\"ts\">\n  import type { HomeProps } from '../types/inertia'\n\n",
      )
      |> string.replace(
        "{ greeting }: { greeting: string }",
        "{ greeting }: HomeProps",
      )
  }
}

fn untyped_home(framework: Framework) -> String {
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

// -- Typed props -------------------------------------------------------------

/// The `Home` page's props, declared as `pages_module` declares them.
fn home_page() -> typed.Page {
  typed.page("Home", [
    typed.declare(typed.prop("greeting", schema.string())),
  ])
}

/// The first types file, as `inertia_types` will write it.
fn home_types() -> String {
  typed.typescript(shared: [], pages: [home_page()])
}

fn pages_module() -> String {
  "//// The props of each typed page, declared with schemas. Controllers send
//// them with `howdy/inertia/typed`, and `inertia_types` writes their
//// TypeScript for the pages under assets/.

import howdy/inertia/typed
import howdy/schema

pub fn greeting() -> typed.Prop(String, typed.Sent) {
  typed.prop(\"greeting\", schema.string())
}

pub fn home() -> typed.Page {
  typed.page(\"Home\", [typed.declare(greeting())])
}

/// Every typed page, for `inertia_types`.
pub fn all() -> List(typed.Page) {
  [home()]
}

/// The props every page shares, declared with `typed.share`.
pub fn shared() -> List(typed.Declared) {
  []
}
"
}

fn types_module(app: String) -> String {
  "//// Write the typed pages' TypeScript to assets/types/inertia.d.ts. `vite`
//// runs this as the declarations change; CI can check the file is current:
////
//// ```sh
//// gleam run -m " <> app <> "/inertia_types -- --check
//// ```

import " <> app <> "/pages
import howdy/inertia/typed

pub fn main() -> Nil {
  typed.write(\"assets/types/inertia.d.ts\", shared: pages.shared(), pages: pages.all())
}
"
}

fn next_steps(
  framework: Framework,
  entry: String,
  app: Option(String),
) -> String {
  let name = case framework {
    React -> "React"
    Vue -> "Vue"
    Svelte -> "Svelte"
  }
  let #(imports, home_route) = case app {
    None -> #(
      "",
      "inertia.render(ctx, \"Home\", [#(\"greeting\", json.string(\"Howdy\"))])",
    )
    Some(app) -> #(
      "  import " <> app <> "/pages\n  import howdy/inertia/typed\n",
      "typed.start(pages.home())
      |> typed.set(pages.greeting(), \"Howdy\")
      |> inertia.respond(ctx)",
    )
  }
  let typed_notes = case app {
    None -> ""
    Some(app) -> "

The Home page's props are typed: declare more in src/" <> app <> "/pages.gleam.
`npx vite` rewrites assets/types/inertia.d.ts as they change, or run
`gleam run -m " <> app <> "/inertia_types`. `npm run typecheck` checks the
pages against it."
  }
  "
Next, install the packages:

  npm install

and serve the pages from the app:

  import howdy/inertia
  import howdy/static
" <> imports <> "
  let pages =
    inertia.new(inertia." <> name <> ", entry: \"" <> entry <> "\")
    |> inertia.error_page(\"Error\")

  howdy.new()
  |> howdy.middleware(inertia.middleware(pages))
  |> howdy.controller(static.serve(at: \"/build\", from: \"priv/static/build\"))
  |> howdy.controller(
    controller.new(\"/\")
    |> controller.get(\"/\", fn(ctx) {
      " <> home_route <> "
    }),
  )
  |> howdy.not_found(fn(ctx) { controller.status(ctx, 404) })

Then run `npx vite` and `gleam run` side by side. For a release, run
`npm run build`; add `|> inertia.ssr` to render pages on the server, with
`npm run ssr` running beside the app." <> typed_notes <> "
"
}
