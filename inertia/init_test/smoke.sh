#!/usr/bin/env bash
# Run `init` for each framework in a new project, build what it writes and
# check the page renders on the server and hydrates in Chromium. Each
# framework runs twice: as `init` sets it up by default, and with
# `--typed`, whose written types must be current and type-check the pages.
# Uses the local @howdy/inertia rather than the published one.
#
#   inertia/init_test/smoke.sh [react vue svelte]
#
# Needs Node 22+ and Chromium (CHROMIUM overrides the binary).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
inertia=$(dirname "$here")
root=$(dirname "$inertia")
frameworks=("${@:-react vue svelte}")
frameworks=(${frameworks[@]})
work=$(mktemp -d)
trap 'fuser -k 8799/tcp 13714/tcp >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

app="$work/smoke_app"
mkdir -p "$app/src"
cat > "$app/gleam.toml" <<TOML
name = "smoke_app"
version = "0.1.0"
target = "erlang"

[dependencies]
gleam_stdlib = ">= 1.0.0 and < 2.0.0"
gleam_erlang = ">= 1.3.0 and < 2.0.0"
gleam_json = ">= 3.1.0 and < 4.0.0"
howdy = { path = "$root" }
howdy_inertia = { path = "$inertia" }
TOML
cd "$app"
"$root/scripts/ci-deps.sh" >/dev/null

for framework in "${frameworks[@]}"; do
for mode in plain typed; do
  echo "== $framework ($mode)"
  rm -rf assets package.json package-lock.json vite.config.js tsconfig.json node_modules priv .gitignore src/smoke_app
  flags=()
  [[ "$mode" == typed ]] && flags=(--typed)
  gleam run -m howdy/inertia/init "$framework" "${flags[@]}" | grep -E '^  (created|updated|exists)'

  case "$framework" in
    react) name=React entry=assets/app.tsx ;;
    vue) name=Vue entry=assets/app.ts ;;
    svelte) name=Svelte entry=assets/app.ts ;;
  esac
  if [[ "$mode" == typed ]]; then
    imports="import howdy/inertia/typed
import smoke_app/pages"
    home='typed.start(pages.home())
        |> typed.set(pages.greeting(), "Howdy")
        |> inertia.respond(ctx)'
  else
    imports="import gleam/json"
    home='inertia.render(ctx, "Home", [#("greeting", json.string("Howdy"))])'
  fi
  cat > src/smoke_app.gleam <<GLEAM
import gleam/erlang/process
import howdy
import howdy/controller
import howdy/inertia
import howdy/static
$imports

pub fn main() {
  let pages =
    inertia.new(inertia.$name, entry: "$entry")
    |> inertia.ssr
    |> inertia.error_page("Error")
  let assert Ok(_) =
    howdy.new()
    |> howdy.middleware(inertia.middleware(pages))
    |> howdy.controller(static.serve(at: "/build", from: "priv/static/build"))
    |> howdy.controller(
      controller.new("/")
      |> controller.get("/", fn(ctx) {
        $home
      }),
    )
    |> howdy.not_found(fn(ctx) { controller.status(ctx, 404) })
    |> howdy.bind(to: "127.0.0.1")
    |> howdy.listening(on: 8799)
    |> howdy.start
  process.sleep_forever()
}
GLEAM

  sed -i "s#\"@howdy/inertia\": \"[^\"]*\"#\"@howdy/inertia\": \"file:$inertia/npm\"#" package.json
  npm install --no-audit --no-fund --loglevel=error
  if [[ "$mode" == typed ]]; then
    # What init wrote is what the app's declarations write, and the pages
    # type-check against it.
    gleam run -m smoke_app/inertia_types -- --check
    npm run typecheck --silent
    # And the types are really applied: a prop the page does not have is
    # an error.
    home_page=$(ls assets/Pages/Home.*)
    cp "$home_page" "$work/home"
    sed -i 's/greeting/greting/g' "$home_page"
    if npm run typecheck --silent >/dev/null 2>&1; then
      echo "a misspelt prop type-checked in $home_page" >&2
      exit 1
    fi
    cp "$work/home" "$home_page"
  fi
  npm run build --silent >/dev/null

  # Stopped by port below; disowned so the shell doesn't report it.
  node priv/ssr/app.js > "$work/ssr.log" 2>&1 & disown
  gleam run > "$work/app.log" 2>&1 & disown
  for _ in $(seq 1 120); do
    curl -sf -o /dev/null http://127.0.0.1:8799/ && curl -sf -o /dev/null http://127.0.0.1:13714/health && break
    sleep 0.5
  done
  node "$here/check.mjs" || { cat "$work/app.log" "$work/ssr.log"; exit 1; }
  fuser -k 8799/tcp 13714/tcp >/dev/null 2>&1 || true
  sleep 1
done
done
