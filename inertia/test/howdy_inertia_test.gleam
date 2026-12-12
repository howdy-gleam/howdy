import gleam/bit_array
import gleam/dict
import gleam/dynamic/decode
import gleam/http/response
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import gleeunit
import howdy
import howdy/body
import howdy/content
import howdy/controller
import howdy/flash
import howdy/health
import howdy/inertia
import howdy/inertia/live
import howdy/problem
import howdy/service
import howdy/testing
import howdy/validate
import howdy/websocket/channel
import simplifile

pub fn main() {
  gleeunit.main()
}

const secret = "0123456789abcdef0123456789abcdef"

fn app_flash() -> flash.Flash {
  flash.new(secret:)
}

/// No dev server and no build, unless a test makes one.
fn config() -> inertia.Inertia {
  inertia.new(inertia.React, entry: "assets/app.tsx")
  |> inertia.build(directory: "build/howdy_inertia_test/none", at: "/build")
  |> inertia.hot_file("build/howdy_inertia_test/none/hot")
  |> inertia.title("Acme")
}

fn app(config: inertia.Inertia) -> howdy.App {
  howdy.new()
  |> howdy.middleware(inertia.middleware(config))
  |> howdy.controller(
    controller.new("/")
    |> controller.get("/users", fn(ctx) {
      inertia.render(ctx, "Users/Index", [
        #("users", json.array(["Ann", "</script>"], json.string)),
      ])
    })
    |> controller.get("/plans", fn(ctx) {
      inertia.page("Plans")
      |> inertia.computed("plans", fn() {
        json.array(["free", "pro"], json.string)
      })
      |> inertia.once("plans")
      |> inertia.computed("rates", fn() { json.int(5) })
      |> inertia.once_for("rates", seconds: 60)
      |> inertia.respond(ctx)
    })
    |> controller.get("/feed", fn(ctx) {
      inertia.page("Feed")
      |> inertia.prop("posts", json.array([1, 2], json.int))
      |> inertia.scroll("posts", inertia.page_numbers(current: 2, last: 3))
      |> inertia.prop("comments", json.array([], json.int))
      |> inertia.scroll(
        "comments",
        inertia.cursors(current: None, previous: None, next: Some("c9"))
          |> inertia.page_name("comments"),
      )
      |> inertia.respond(ctx)
    })
    |> controller.get("/orders/1", fn(ctx) {
      inertia.page("Orders/Show")
      |> inertia.prop("order", json.string("paid"))
      |> inertia.defer("history", fn() { json.array([], json.int) })
      |> inertia.live("order", on: [
        live.on(live.private("orders.1"), ["OrderUpdated", "OrderShipped"]),
        live.on(live.public("stats"), ["Tick"]),
      ])
      |> inertia.live("history", on: [
        live.on(live.private("orders.1"), ["OrderUpdated"]),
      ])
      |> inertia.live_throttle("order", 5000)
      |> inertia.respond(ctx)
    })
    |> controller.post("/orders/1", fn(ctx) {
      live.broadcast_to_others(ctx, live.private("orders.1"), "OrderUpdated", [
        #("order", json.string("shipped")),
      ])
      controller.status(ctx, 204)
    })
    |> controller.get("/live", fn(ctx) {
      live.socket(ctx, authorize: fn(channel) {
        live.name(channel) == "orders.1"
      })
    })
    |> controller.get("/plain", fn(ctx) {
      inertia.page("Plain") |> inertia.without_ssr |> inertia.respond(ctx)
    })
    |> controller.get("/dashboard", fn(ctx) {
      inertia.page("Dashboard")
      |> inertia.prop("name", json.string("Ann"))
      |> inertia.computed("count", fn() { json.int(3) })
      |> inertia.optional("report", fn() { json.string("big") })
      |> inertia.always("now", json.int(12))
      |> inertia.defer("stats", fn() { json.int(1) })
      |> inertia.defer_in("feed", group: "slow", value: fn() { json.int(2) })
      |> inertia.prop("posts", json.array([1, 2], json.int))
      |> inertia.merge("posts")
      |> inertia.respond(ctx)
    })
    |> controller.put("/users/1", fn(ctx) {
      inertia.redirect(ctx, to: "/users")
    })
    |> controller.post("/users", fn(ctx) { inertia.redirect(ctx, to: "/users") })
    |> controller.post("/jump", fn(ctx) {
      inertia.redirect(ctx, to: "/users#bottom")
    })
    |> controller.get("/away", fn(ctx) {
      inertia.location(ctx, "https://example.com/pay")
    })
    |> controller.get("/back", fn(ctx) { inertia.back(ctx) })
    |> controller.post("/signup", fn(ctx) {
      inertia.back(ctx)
      |> inertia.with_errors(ctx, [
        service.FieldError("email", problem.NotEmail),
        service.FieldError("email", problem.Required),
        service.FieldError("age", problem.TooSmall(13)),
      ])
      |> flash.put(app_flash(), flash.Danger, "Check the form")
    })
    |> controller.post("/login", fn(ctx) {
      inertia.back(ctx)
      |> inertia.with_error(ctx, field: "email", message: "Wrong password")
    })
    |> controller.get("/signup", fn(ctx) { inertia.render(ctx, "Signup", []) }),
  )
}

fn get(path: String) {
  testing.get(path)
}

fn visit(req) {
  req
  |> testing.header("x-inertia", "true")
  |> testing.header("x-requested-with", "XMLHttpRequest")
}

// -- Pages -------------------------------------------------------------------

pub fn first_visit_is_an_html_document_test() {
  let res = get("/users?page=2") |> testing.send(app(config()))
  let body = testing.text(res)

  assert res.status == 200
  assert response.get_header(res, "content-type")
    == Ok("text/html; charset=utf-8")
  assert response.get_header(res, "vary") == Ok("X-Inertia")
  assert string.contains(body, "<title>Acme</title>")
  assert string.contains(
    body,
    "<script data-page=\"app\" type=\"application/json\">{\"component\":\"Users/Index\",\"props\":{\"errors\":{},\"users\":[\"Ann\",\"\\u003c/script>\"]},\"url\":\"/users?page=2\",\"version\":\"\"}</script>\n<div id=\"app\"></div>",
  )
  assert !string.contains(body, "</script>\"")
}

pub fn inertia_visit_is_json_test() {
  let res = get("/users") |> visit |> testing.send(app(config()))

  assert res.status == 200
  assert response.get_header(res, "x-inertia") == Ok("true")
  assert response.get_header(res, "vary") == Ok("X-Inertia")
  assert testing.text(res)
    == "{\"component\":\"Users/Index\",\"props\":{\"errors\":{},\"users\":[\"Ann\",\"</script>\"]},\"url\":\"/users\",\"version\":\"\"}"
}

pub fn shared_props_test() {
  let config =
    config()
    |> inertia.share(fn(_ctx) {
      [#("app", json.string("Acme")), #("users", json.null())]
    })
  let res = get("/users") |> visit |> testing.send(app(config))

  assert testing.text(res)
    == "{\"component\":\"Users/Index\",\"props\":{\"errors\":{},\"app\":\"Acme\",\"users\":[\"Ann\",\"</script>\"]},\"url\":\"/users\",\"version\":\"\",\"sharedProps\":[\"app\",\"users\"]}"
}

pub fn full_visit_leaves_out_optional_and_deferred_props_test() {
  let res = get("/dashboard") |> visit |> testing.send(app(config()))

  assert testing.text(res)
    == "{\"component\":\"Dashboard\",\"props\":{\"errors\":{},\"name\":\"Ann\",\"count\":3,\"now\":12,\"posts\":[1,2]},\"url\":\"/dashboard\",\"version\":\"\",\"mergeProps\":[\"posts\"],\"deferredProps\":{\"default\":[\"stats\"],\"slow\":[\"feed\"]}}"
}

pub fn partial_reload_sends_what_it_asks_for_test() {
  let res =
    get("/dashboard")
    |> visit
    |> testing.header("x-inertia-partial-component", "Dashboard")
    |> testing.header("x-inertia-partial-data", "stats, report,posts")
    |> testing.send(app(config()))

  assert testing.text(res)
    == "{\"component\":\"Dashboard\",\"props\":{\"errors\":{},\"report\":\"big\",\"now\":12,\"stats\":1,\"posts\":[1,2]},\"url\":\"/dashboard\",\"version\":\"\",\"mergeProps\":[\"posts\"]}"
}

pub fn partial_reload_except_and_reset_test() {
  let res =
    get("/dashboard")
    |> visit
    |> testing.header("x-inertia-partial-component", "Dashboard")
    |> testing.header("x-inertia-partial-except", "name,now")
    |> testing.header("x-inertia-reset", "posts")
    |> testing.send(app(config()))

  // `now` is always sent; `posts` is reset, so it replaces rather than merges.
  assert testing.text(res)
    == "{\"component\":\"Dashboard\",\"props\":{\"errors\":{},\"count\":3,\"report\":\"big\",\"now\":12,\"stats\":1,\"feed\":2,\"posts\":[1,2]},\"url\":\"/dashboard\",\"version\":\"\"}"
}

pub fn partial_reload_of_another_component_is_a_full_visit_test() {
  let res =
    get("/dashboard")
    |> visit
    |> testing.header("x-inertia-partial-component", "Other")
    |> testing.header("x-inertia-partial-data", "report")
    |> testing.send(app(config()))

  assert string.contains(testing.text(res), "\"deferredProps\"")
  assert !string.contains(testing.text(res), "\"report\"")
}

pub fn nested_partial_data_sends_the_top_level_prop_test() {
  let res =
    get("/dashboard")
    |> visit
    |> testing.header("x-inertia-partial-component", "Dashboard")
    |> testing.header("x-inertia-partial-data", "report.total")
    |> testing.send(app(config()))

  assert string.contains(testing.text(res), "\"report\":\"big\"")
  assert !string.contains(testing.text(res), "\"name\"")
}

pub fn history_flags_test() {
  let app =
    howdy.new()
    |> howdy.middleware(inertia.middleware(config() |> inertia.encrypt_history))
    |> howdy.controller(
      controller.new("/")
      |> controller.get("/out", fn(ctx) {
        inertia.page("Out") |> inertia.clear_history |> inertia.respond(ctx)
      }),
    )
  let res = get("/out") |> visit |> testing.send(app)

  assert string.contains(
    testing.text(res),
    "\"encryptHistory\":true,\"clearHistory\":true",
  )
}

// -- Versions and redirects --------------------------------------------------

pub fn stale_assets_get_a_409_test() {
  let config = config() |> inertia.version("abc")
  let res =
    get("/users?page=2")
    |> visit
    |> testing.header("x-inertia-version", "old")
    |> testing.send(app(config))

  assert res.status == 409
  assert response.get_header(res, "x-inertia-location") == Ok("/users?page=2")
  assert response.get_header(res, "x-inertia-version") == Ok("abc")
  assert response.get_header(res, "x-inertia") == Error(Nil)

  let res =
    get("/users")
    |> visit
    |> testing.header("x-inertia-version", "abc")
    |> testing.send(app(config))
  assert res.status == 200
  assert string.contains(testing.text(res), "\"version\":\"abc\"")

  // Only Inertia GETs are checked.
  let res = get("/users") |> testing.send(app(config))
  assert res.status == 200
}

pub fn redirect_after_put_is_303_test() {
  let res =
    testing.put("/users/1", json.null()) |> visit |> testing.send(app(config()))
  assert res.status == 303
  assert response.get_header(res, "location") == Ok("/users")

  let res =
    testing.post("/users", json.null()) |> visit |> testing.send(app(config()))
  assert res.status == 302

  // Without Inertia the response is left alone.
  let res = testing.put("/users/1", json.null()) |> testing.send(app(config()))
  assert res.status == 302
}

pub fn redirect_with_fragment_test() {
  let res =
    testing.post("/jump", json.null()) |> visit |> testing.send(app(config()))
  assert res.status == 409
  assert response.get_header(res, "x-inertia-redirect") == Ok("/users#bottom")
  assert response.get_header(res, "location") == Error(Nil)
}

pub fn external_location_test() {
  let res = get("/away") |> visit |> testing.send(app(config()))
  assert res.status == 409
  assert response.get_header(res, "x-inertia-location")
    == Ok("https://example.com/pay")

  let res = get("/away") |> testing.send(app(config()))
  assert res.status == 302
  assert response.get_header(res, "location") == Ok("https://example.com/pay")
}

pub fn back_stays_in_the_app_test() {
  let back = fn(referer) {
    let res =
      get("/back")
      |> testing.header("referer", referer)
      |> testing.send(app(config()))
    response.get_header(res, "location")
  }
  assert back("https://acme.test/users?page=2") == Ok("/users?page=2")
  assert back("https://evil.test//evil.test/x") == Ok("/")
  assert back("//evil.test/x") == Ok("/x")
  let res = get("/back") |> testing.send(app(config()))
  assert response.get_header(res, "location") == Ok("/")
}

// -- Errors and flash --------------------------------------------------------

fn follow(res: response.Response(content.Content), path: String, extra) {
  testing.cookies(res)
  |> list.fold(get(path) |> visit |> extra, fn(req, cookie) {
    testing.cookie(req, cookie.0, cookie.1)
  })
}

pub fn errors_survive_the_redirect_test() {
  let config = config() |> inertia.flash(app_flash())
  let res =
    testing.post("/signup", json.null())
    |> visit
    |> testing.header("referer", "http://localhost/signup")
    |> testing.send(app(config))
  assert res.status == 302
  assert response.get_header(res, "location") == Ok("/signup")

  let page =
    follow(res, "/signup", fn(req) { req }) |> testing.send(app(config))
  let body = testing.text(page)
  assert string.contains(
    body,
    "\"errors\":{\"email\":\"must be a valid email address\",\"age\":\"must be at least 13\"}",
  )
    as body
  assert string.contains(
    body,
    "\"flash\":{\"messages\":[{\"level\":\"danger\",\"text\":\"Check the form\"}]}",
  )
  // Both cookies are cleared, so they show once.
  assert testing.cookies(page)
    |> list.all(fn(cookie) { cookie.1 == "" })
  assert list.length(testing.cookies(page)) == 2
}

pub fn error_bags_test() {
  let config = config() |> inertia.flash(app_flash())
  let res =
    testing.post("/login", json.null())
    |> visit
    |> testing.header("x-inertia-error-bag", "login")
    |> testing.send(app(config))

  let page =
    follow(res, "/signup", fn(req) { req }) |> testing.send(app(config))
  assert string.contains(
    testing.text(page),
    "\"errors\":{\"login\":{\"email\":\"Wrong password\"}}",
  )
}

pub fn prefetch_leaves_the_flash_test() {
  let config = config() |> inertia.flash(app_flash())
  let res =
    testing.post("/login", json.null()) |> visit |> testing.send(app(config))
  let page =
    follow(res, "/signup", testing.header(_, "purpose", "prefetch"))
    |> testing.send(app(config))
  assert string.contains(testing.text(page), "\"errors\":{}")
  assert testing.cookies(page) == []
}

pub fn translated_errors_test() {
  let config =
    config()
    |> inertia.flash(app_flash())
    |> inertia.error_messages(fn(_request) {
      problem.Messages(..problem.english(), email: "pas un e-mail")
    })
  let res =
    testing.post("/signup", json.null()) |> visit |> testing.send(app(config))
  let page =
    follow(res, "/signup", fn(req) { req }) |> testing.send(app(config))
  assert string.contains(testing.text(page), "\"email\":\"pas un e-mail\"")
}

// -- Assets ------------------------------------------------------------------

fn fresh(name: String) -> String {
  let dir = "build/howdy_inertia_test/" <> name
  let _ = simplifile.delete(dir)
  let assert Ok(Nil) = simplifile.create_directory_all(dir <> "/.vite")
  dir
}

pub fn built_assets_test() {
  let dir = fresh("built")
  let manifest =
    "{
      \"assets/app.tsx\": {\"file\": \"assets/app-1.js\", \"isEntry\": true,
        \"css\": [\"assets/app-1.css\"], \"imports\": [\"_vendor.js\"]},
      \"_vendor.js\": {\"file\": \"assets/vendor-1.js\", \"css\": [\"assets/vendor-1.css\"],
        \"imports\": [\"_shared.js\"]},
      \"_shared.js\": {\"file\": \"assets/shared-1.js\", \"imports\": [\"_vendor.js\"]}
    }"
  let assert Ok(Nil) = simplifile.write(dir <> "/.vite/manifest.json", manifest)
  let config =
    config()
    |> inertia.build(directory: dir, at: "/static/build/")
    |> inertia.hot_file(dir <> "/hot")
  let body = get("/users") |> testing.send(app(config)) |> testing.text

  assert string.contains(
    body,
    "<link rel=\"stylesheet\" href=\"/static/build/assets/app-1.css\">
<link rel=\"stylesheet\" href=\"/static/build/assets/vendor-1.css\">
<link rel=\"modulepreload\" href=\"/static/build/assets/vendor-1.js\">
<link rel=\"modulepreload\" href=\"/static/build/assets/shared-1.js\">
<script type=\"module\" src=\"/static/build/assets/app-1.js\"></script>",
  )
    as body
  // The version is the manifest's MD5.
  assert string.contains(body, "\"version\":\"")
  assert !string.contains(body, "\"version\":\"\"")

  // A rebuild changes the version.
  let version = fn() {
    let res = get("/users") |> testing.send(app(config))
    let assert Ok(#(_, rest)) =
      string.split_once(testing.text(res), "\"version\":\"")
    let assert Ok(#(version, _)) = string.split_once(rest, "\"")
    version
  }
  let before = version()
  let assert Ok(Nil) =
    simplifile.write(
      dir <> "/.vite/manifest.json",
      string.replace(manifest, "app-1.js", "app-2.js"),
    )
  assert version() != before
}

pub fn dev_server_test() {
  let dir = fresh("dev")
  let assert Ok(Nil) =
    simplifile.write(dir <> "/hot", "http://localhost:5173/\n")
  let react =
    config()
    |> inertia.build(directory: dir, at: "/build")
    |> inertia.hot_file(dir <> "/hot")
  let body = get("/users") |> testing.send(app(react)) |> testing.text

  assert string.contains(
    body,
    "<script type=\"module\" src=\"http://localhost:5173/@vite/client\"></script>",
  )
  assert string.contains(
    body,
    "import RefreshRuntime from \"http://localhost:5173/@react-refresh\"",
  )
  assert string.contains(
    body,
    "<script type=\"module\" src=\"http://localhost:5173/assets/app.tsx\"></script>",
  )

  let vue =
    inertia.new(inertia.Vue, entry: "assets/app.ts")
    |> inertia.hot_file(dir <> "/hot")
  let body = get("/users") |> testing.send(app(vue)) |> testing.text
  assert !string.contains(body, "@react-refresh")
  assert string.contains(body, "http://localhost:5173/assets/app.ts")
}

pub fn custom_layout_test() {
  let config =
    config()
    |> inertia.layout(fn(root) {
      "<main data-title=\"" <> root.title <> "\">" <> root.app <> "</main>"
    })
  let body = get("/users") |> testing.send(app(config)) |> testing.text
  assert string.starts_with(body, "<main data-title=\"Acme\"><script data-page")
}

// -- Server-side rendering ---------------------------------------------------

/// A stand-in for Inertia's SSR server on a free port, answering `path` with
/// `answer` applied to the posted page's component. Returns its URL.
fn ssr_server(
  path: String,
  answer: fn(controller.Context, String) -> response.Response(content.Content),
  run: fn(String) -> a,
) -> a {
  let assert Ok(started) =
    howdy.new()
    |> howdy.controller(
      controller.new("/")
      |> controller.post(path, fn(ctx) {
        let assert Ok(bits) = controller.read_body(ctx, limit: 1_000_000)
        let assert Ok(page) = bit_array.to_string(bits)
        let assert Ok(component) =
          json.parse(page, decode.at(["component"], decode.string))
        answer(ctx, component)
      }),
    )
    |> howdy.bind(to: "127.0.0.1")
    |> howdy.listening(on: 0)
    |> howdy.start
  use <- testing.cleanup(after: fn() { howdy.stop(started.pid) })
  run("http://127.0.0.1:" <> int.to_string(started.data.port))
}

fn rendered(ctx: controller.Context, component: String) {
  controller.json(
    ctx,
    json.object([
      #("head", json.array(["<title inertia>Rendered</title>"], json.string)),
      #(
        "body",
        json.string(
          "<script data-page=\"app\" type=\"application/json\">{}</script>"
          <> "<div data-server-rendered=\"true\" id=\"app\"><h1>"
          <> component
          <> "</h1></div>",
        ),
      ),
    ]),
  )
}

pub fn ssr_renders_the_first_visit_test() {
  use url <- ssr_server("/render", rendered)
  let config = config() |> inertia.ssr_url(url <> "/")
  let body = get("/users") |> testing.send(app(config)) |> testing.text

  assert string.contains(
    body,
    "<div data-server-rendered=\"true\" id=\"app\"><h1>Users/Index</h1></div>",
  )
    as body
  // The page's own title replaces the configured one.
  assert string.contains(body, "<title inertia>Rendered</title>")
  assert !string.contains(body, "<title>Acme</title>")
  assert !string.contains(body, "<div id=\"app\"></div>")
}

pub fn ssr_leaves_inertia_visits_alone_test() {
  use url <- ssr_server("/render", rendered)
  let config = config() |> inertia.ssr_url(url)
  let res = get("/users") |> visit |> testing.send(app(config))

  assert response.get_header(res, "x-inertia") == Ok("true")
  assert !string.contains(testing.text(res), "Rendered")
}

pub fn without_ssr_test() {
  use url <- ssr_server("/render", rendered)
  let config = config() |> inertia.ssr_url(url)
  let body = get("/plain") |> testing.send(app(config)) |> testing.text

  assert string.contains(body, "<div id=\"app\"></div>")
  assert !string.contains(body, "data-server-rendered")
}

pub fn ssr_errors_fall_back_to_the_browser_test() {
  use url <- ssr_server("/render", fn(ctx, _) {
    controller.json(
      ctx,
      json.object([#("error", json.string("window is not defined"))]),
    )
    |> controller.with_status(500)
  })
  let config = config() |> inertia.ssr_url(url)
  let body = get("/users") |> testing.send(app(config)) |> testing.text

  assert string.contains(body, "<title>Acme</title>")
  assert string.contains(
    body,
    "<script data-page=\"app\" type=\"application/json\">{\"component\":\"Users/Index\"",
  )
  assert string.contains(body, "<div id=\"app\"></div>")
}

pub fn unreachable_ssr_server_falls_back_test() {
  let config = config() |> inertia.ssr_url("http://127.0.0.1:1")
  let res = get("/users") |> testing.send(app(config))

  assert res.status == 200
  assert string.contains(testing.text(res), "<div id=\"app\"></div>")
}

pub fn ssr_uses_the_vite_dev_server_test() {
  use url <- ssr_server("/__inertia_ssr", rendered)
  let dir = fresh("ssr_dev")
  let assert Ok(Nil) = simplifile.write(dir <> "/hot", url)
  // The SSR server itself is not running: in development Vite renders.
  let config =
    config()
    |> inertia.hot_file(dir <> "/hot")
    |> inertia.ssr_url("http://127.0.0.1:1")
  let body = get("/users") |> testing.send(app(config)) |> testing.text

  assert string.contains(body, "<h1>Users/Index</h1>") as body
  assert string.contains(body, url <> "/@vite/client")
}

pub fn vite_warming_up_falls_back_test() {
  use url <- ssr_server("/__inertia_ssr", fn(ctx, _) {
    controller.json(ctx, json.null())
  })
  let dir = fresh("ssr_warming")
  let assert Ok(Nil) = simplifile.write(dir <> "/hot", url)
  let config = config() |> inertia.hot_file(dir <> "/hot") |> inertia.ssr
  let body = get("/users") |> testing.send(app(config)) |> testing.text

  assert string.contains(body, "<div id=\"app\"></div>")
}

/// A server answering `GET path` with `status`. Returns its URL.
fn get_server(path: String, status: Int, run: fn(String) -> a) -> a {
  let assert Ok(started) =
    howdy.new()
    |> howdy.controller(
      controller.new("/")
      |> controller.get(path, fn(ctx) { controller.status(ctx, status) }),
    )
    |> howdy.bind(to: "127.0.0.1")
    |> howdy.listening(on: 0)
    |> howdy.start
  use <- testing.cleanup(after: fn() { howdy.stop(started.pid) })
  run("http://127.0.0.1:" <> int.to_string(started.data.port))
}

pub fn ssr_health_check_test() {
  use url <- get_server("/health", 200)
  let check = config() |> inertia.ssr_url(url) |> inertia.ssr_health_check
  assert check() == Ok(Nil)
}

pub fn ssr_health_check_fails_test() {
  use url <- get_server("/health", 503)
  let check = config() |> inertia.ssr_url(url) |> inertia.ssr_health_check
  assert check() == Error(url <> "/health answered 503")

  let check =
    config()
    |> inertia.ssr_url("http://127.0.0.1:1")
    |> inertia.ssr_health_check
  let assert Error(reason) = check()
  assert string.starts_with(reason, "cannot reach http://127.0.0.1:1/health")
}

pub fn ssr_health_check_passes_without_ssr_test() {
  assert inertia.ssr_health_check(config())() == Ok(Nil)
}

pub fn ssr_health_check_uses_the_vite_dev_server_test() {
  use url <- get_server("/@vite/client", 200)
  let dir = fresh("ssr_health_dev")
  let assert Ok(Nil) = simplifile.write(dir <> "/hot", url)
  let check =
    config()
    |> inertia.hot_file(dir <> "/hot")
    |> inertia.ssr_url("http://127.0.0.1:1")
    |> inertia.ssr_health_check
  assert check() == Ok(Nil)
}

pub fn ssr_health_endpoint_test() {
  let pages = config() |> inertia.ssr_url("http://127.0.0.1:1")
  let app =
    app(pages)
    |> howdy.health_check(health.new())
    |> howdy.health_check(
      health.new()
      |> health.at("/up/ssr")
      |> health.check("ssr", inertia.ssr_health_check(pages)),
    )

  // The app stays up while the renderer is down; the SSR endpoint says so.
  assert { get("/up") |> testing.send(app) }.status == 200
  assert { get("/up/ssr") |> testing.send(app) }.status == 503
}

// -- Once props --------------------------------------------------------------

pub fn once_props_test() {
  let res = get("/plans") |> visit |> testing.send(app(config()))
  let body = testing.text(res)

  assert string.contains(
    body,
    "\"props\":{\"errors\":{},\"plans\":[\"free\",\"pro\"],\"rates\":5}",
  )
    as body
  assert string.contains(
    body,
    "\"onceProps\":{\"plans\":{\"prop\":\"plans\",\"expiresAt\":null},\"rates\":{\"prop\":\"rates\",\"expiresAt\":",
  )
    as body
}

pub fn once_props_the_browser_has_are_not_sent_test() {
  let res =
    get("/plans")
    |> visit
    |> testing.header("x-inertia-except-once-props", "plans")
    |> testing.send(app(config()))
  let body = testing.text(res)

  assert string.contains(body, "\"props\":{\"errors\":{},\"rates\":5}") as body
  // The browser keeps its copy because the metadata still comes.
  assert string.contains(
    body,
    "\"plans\":{\"prop\":\"plans\",\"expiresAt\":null}",
  )

  // A first visit is not an Inertia visit, so it always sends them.
  let html =
    get("/plans")
    |> testing.header("x-inertia-except-once-props", "plans")
    |> testing.send(app(config()))
    |> testing.text
  assert string.contains(html, "\"plans\":[\"free\",\"pro\"]")
}

pub fn once_props_asked_for_by_name_are_sent_test() {
  let res =
    get("/plans")
    |> visit
    |> testing.header("x-inertia-except-once-props", "plans")
    |> testing.header("x-inertia-partial-component", "Plans")
    |> testing.header("x-inertia-partial-data", "plans")
    |> testing.send(app(config()))

  assert string.contains(
    testing.text(res),
    "\"props\":{\"errors\":{},\"plans\":[\"free\",\"pro\"]}",
  )
}

pub fn once_for_expires_test() {
  let res = get("/plans") |> visit |> testing.send(app(config()))
  let assert Ok(expires) =
    testing.json(
      res,
      decode.at(["onceProps", "rates", "expiresAt"], decode.int),
    )
  let now = now_ms()
  assert expires > now + 55_000 && expires <= now + 60_000
}

@external(erlang, "howdy_inertia_ffi", "now_ms")
fn now_ms() -> Int

pub fn share_once_test() {
  let config =
    config()
    |> inertia.share_once("countries", fn(_ctx) {
      json.array(["NZ"], json.string)
    })
  let res =
    get("/users")
    |> visit
    |> testing.header("x-inertia-except-once-props", "countries")
    |> testing.send(app(config))
  let body = testing.text(res)

  assert !string.contains(body, "\"countries\":[")
  assert string.contains(
    body,
    "\"onceProps\":{\"countries\":{\"prop\":\"countries\",\"expiresAt\":null}}",
  )
  assert string.contains(body, "\"sharedProps\":[\"countries\"]")
}

// -- Infinite scroll ---------------------------------------------------------

pub fn scroll_props_test() {
  let body =
    get("/feed") |> visit |> testing.send(app(config())) |> testing.text

  assert string.contains(
    body,
    "\"props\":{\"errors\":{},\"posts\":{\"data\":[1,2]},\"comments\":{\"data\":[]}}",
  )
    as body
  assert string.contains(
    body,
    "\"mergeProps\":[\"posts.data\",\"comments.data\"]",
  )
  assert string.contains(
    body,
    "\"scrollProps\":{\"posts\":{\"pageName\":\"page\",\"previousPage\":1,\"nextPage\":3,\"currentPage\":2,\"reset\":false},\"comments\":{\"pageName\":\"comments\",\"previousPage\":null,\"nextPage\":\"c9\",\"currentPage\":null,\"reset\":false}}",
  )
    as body
}

pub fn scroll_props_loading_backwards_prepend_test() {
  let body =
    get("/feed?page=1")
    |> visit
    |> testing.header("x-inertia-partial-component", "Feed")
    |> testing.header("x-inertia-partial-data", "posts")
    |> testing.header("x-inertia-infinite-scroll-merge-intent", "prepend")
    |> testing.send(app(config()))
    |> testing.text

  assert string.contains(body, "\"prependProps\":[\"posts.data\"]") as body
  assert !string.contains(body, "mergeProps")
  assert !string.contains(body, "\"comments\"")
}

pub fn scroll_props_reset_test() {
  let body =
    get("/feed")
    |> visit
    |> testing.header("x-inertia-partial-component", "Feed")
    |> testing.header("x-inertia-partial-data", "posts")
    |> testing.header("x-inertia-reset", "posts")
    |> testing.send(app(config()))
    |> testing.text

  assert !string.contains(body, "mergeProps") as body
  assert string.contains(body, "\"reset\":true")
}

// -- Live props --------------------------------------------------------------

pub fn live_props_test() {
  let body =
    get("/orders/1") |> visit |> testing.send(app(config())) |> testing.text

  // Listed even for the deferred prop, which is not in this response.
  assert string.contains(
    body,
    "\"liveProps\":{\"order\":{\"listeners\":[{\"channel\":{\"name\":\"orders.1\",\"type\":\"private\"},\"events\":[\"OrderUpdated\",\"OrderShipped\"]},{\"channel\":{\"name\":\"stats\",\"type\":\"public\"},\"events\":[\"Tick\"]}],\"throttle\":5000},\"history\":{\"listeners\":[{\"channel\":{\"name\":\"orders.1\",\"type\":\"private\"},\"events\":[\"OrderUpdated\"]}]}}",
  )
    as body
}

pub fn live_props_in_partial_reloads_test() {
  let body =
    get("/orders/1")
    |> visit
    |> testing.header("x-inertia-partial-component", "Orders/Show")
    |> testing.header("x-inertia-partial-data", "history")
    |> testing.send(app(config()))
    |> testing.text

  assert string.contains(body, "\"liveProps\":{\"history\":") as body
  assert !string.contains(body, "\"order\":{\"listeners\"")
}

// -- The live socket ---------------------------------------------------------

type Socket

@external(erlang, "howdy_inertia_test_ffi", "ws_open")
fn ws_open(port: Int, path: String) -> Socket

@external(erlang, "howdy_inertia_test_ffi", "ws_send")
fn ws_send(socket: Socket, text: String) -> Nil

@external(erlang, "howdy_inertia_test_ffi", "ws_recv")
fn ws_recv(socket: Socket) -> Result(String, Nil)

@external(erlang, "howdy_inertia_test_ffi", "ws_close")
fn ws_close(socket: Socket) -> Nil

fn with_live_socket(run: fn(Socket, String) -> a) -> a {
  let assert Ok(started) =
    app(config())
    |> howdy.bind(to: "127.0.0.1")
    |> howdy.listening(on: 0)
    |> howdy.start
  use <- testing.cleanup(after: fn() { howdy.stop(started.pid) })
  let socket = ws_open(started.data.port, "/live")
  use <- testing.cleanup(after: fn() { ws_close(socket) })
  let assert Ok(hello) = ws_recv(socket)
  let assert Ok(id) =
    json.parse(hello, {
      use kind <- decode.field("type", decode.string)
      use id <- decode.field("socketId", decode.string)
      case kind {
        "connected" -> decode.success(id)
        _ -> decode.failure("", "connected")
      }
    })
  run(socket, id)
}

fn subscribe(socket: Socket, name: String, kind: String) -> Nil {
  ws_send(
    socket,
    "{\"type\":\"subscribe\",\"channel\":{\"name\":\""
      <> name
      <> "\",\"type\":\""
      <> kind
      <> "\"}}",
  )
}

/// Wait until `count` sockets listen on the channel, as joining happens
/// in the socket's own process.
fn await_listeners(topic: String, count: Int, tries: Int) -> Nil {
  case channel.size(topic) >= count, tries {
    True, _ -> Nil
    False, 0 -> panic as { "nobody joined " <> topic }
    False, _ -> {
      sleep(10)
      await_listeners(topic, count, tries - 1)
    }
  }
}

@external(erlang, "timer", "sleep")
fn sleep(milliseconds: Int) -> a

pub fn live_socket_delivers_broadcasts_test() {
  use socket, id <- with_live_socket
  assert string.length(id) == 32

  subscribe(socket, "stats", "public")
  await_listeners("howdy_inertia:public:stats", 1, 100)
  live.broadcast(live.public("stats"), "Tick", [])

  assert ws_recv(socket)
    == Ok(
      "{\"type\":\"event\",\"channel\":\"public:stats\",\"payload\":{\"__inertia\":{\"event\":\"Tick\"}}}",
    )
}

pub fn live_socket_authorizes_private_channels_test() {
  use socket, _id <- with_live_socket

  subscribe(socket, "orders.2", "private")
  assert ws_recv(socket)
    == Ok("{\"type\":\"rejected\",\"channel\":\"private:orders.2\"}")
  live.broadcast(live.private("orders.2"), "OrderUpdated", [])
  assert ws_recv(socket) == Error(Nil)

  // A socket served by `socket` does not know who the visitor is, so it
  // refuses presence channels.
  subscribe(socket, "orders.1", "presence")
  assert ws_recv(socket)
    == Ok("{\"type\":\"rejected\",\"channel\":\"presence:orders.1\"}")

  // Encrypted channels are not served, even ones `authorize` allows; the
  // page is told so rather than left waiting.
  subscribe(socket, "orders.1", "encrypted-private")
  assert ws_recv(socket)
    == Ok("{\"type\":\"rejected\",\"channel\":\"encrypted-private:orders.1\"}")
}

pub fn broadcast_to_others_test() {
  use socket, id <- with_live_socket

  subscribe(socket, "orders.1", "private")
  await_listeners("howdy_inertia:private:orders.1", 1, 100)
  let res =
    testing.post("/orders/1", json.null())
    |> testing.header("x-socket-id", id)
    |> testing.send(app(config()))
  assert res.status == 204

  // The socket that caused it gets its own id back, so its page skips it.
  assert ws_recv(socket)
    == Ok(
      "{\"type\":\"event\",\"channel\":\"private:orders.1\",\"payload\":{\"__inertia\":{\"event\":\"OrderUpdated\",\"props\":{\"order\":\"shipped\"},\"socketId\":\""
      <> id
      <> "\"}}}",
    )
}

// -- Precognition ------------------------------------------------------------

type Signup {
  Signup(email: String, age: Int, items: List(String))
}

fn signup_app() -> howdy.App {
  let config = config() |> inertia.flash(app_flash())
  howdy.new()
  |> howdy.middleware(inertia.middleware(config))
  |> howdy.controller(
    controller.new("/")
    |> controller.post("/signups", fn(ctx) {
      let decoder = {
        use email <- decode.optional_field("email", "", decode.string)
        use age <- decode.optional_field("age", 0, decode.int)
        use items <- decode.optional_field(
          "items",
          [],
          decode.list(decode.string),
        )
        decode.success(Signup(email:, age:, items:))
      }
      use input <- body.json(ctx, decoder)
      let result = {
        use email <- validate.field("email", input.email, [validate.email()])
        use age <- validate.field("age", input.age, [validate.min(13)])
        let item_errors =
          list.index_map(input.items, fn(item, index) {
            case item {
              "" ->
                Error(service.FieldError(
                  "items." <> int.to_string(index) <> ".name",
                  problem.Blank,
                ))
              _ -> Ok(item)
            }
          })
          |> list.filter_map(fn(result) {
            case result {
              Error(error) -> Ok(error)
              Ok(_) -> Error(Nil)
            }
          })
        case item_errors {
          [] -> validate.ok(Signup(email:, age:, items: input.items))
          errors -> Error(errors)
        }
      }
      use signup <- inertia.validate(ctx, result)
      // Only a real submit gets here.
      inertia.redirect(ctx, to: "/welcome/" <> signup.email)
    }),
  )
}

fn signup(fields: List(#(String, json.Json))) {
  testing.post("/signups", json.object(fields))
  |> testing.header("referer", "http://localhost/signup")
}

fn precognitive(req) {
  req |> testing.header("precognition", "true")
}

fn good() {
  [#("email", json.string("ann@example.com")), #("age", json.int(30))]
}

pub fn precognition_answers_valid_input_with_204_test() {
  let res = signup(good()) |> precognitive |> testing.send(signup_app())

  assert res.status == 204
  assert response.get_header(res, "precognition") == Ok("true")
  assert response.get_header(res, "precognition-success") == Ok("true")
  assert response.get_header(res, "vary") == Ok("Precognition, X-Inertia")
  assert testing.cookies(res) == []
}

pub fn precognition_answers_invalid_input_with_422_test() {
  let res =
    signup([#("email", json.string("nope")), #("age", json.int(9))])
    |> precognitive
    |> testing.send(signup_app())

  assert res.status == 422
  assert response.get_header(res, "precognition") == Ok("true")
  assert response.get_header(res, "precognition-success") == Error(Nil)
  let errors =
    decode.at(
      ["errors"],
      decode.dict(decode.string, decode.list(decode.string)),
    )
  let assert Ok(errors) = testing.json(res, errors)
  assert dict.to_list(errors)
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
    == [
      #("age", ["must be at least 13"]),
      #("email", ["must be a valid email address"]),
    ]
  // Nothing is kept for a page to show later.
  assert testing.cookies(res) == []
}

pub fn precognition_checks_only_the_fields_asked_about_test() {
  let bad = [#("email", json.string("nope")), #("age", json.int(9))]
  let only = fn(fields) {
    signup(bad)
    |> precognitive
    |> testing.header("precognition-validate-only", fields)
    |> testing.send(signup_app())
  }

  let res = only("age")
  assert res.status == 422
  let assert Ok(fields) =
    testing.json(
      res,
      decode.at(["errors"], decode.dict(decode.string, decode.dynamic)),
    )
  assert dict.keys(fields) == ["age"]

  // The email is wrong too, but the form has not asked about it yet.
  assert only("name").status == 204
}

pub fn precognition_matches_wildcard_fields_test() {
  let res =
    signup([#("items", json.array(["a", ""], json.string)), ..good()])
    |> precognitive
    |> testing.header("precognition-validate-only", "email,items.*.name")
    |> testing.send(signup_app())

  assert res.status == 422
  let assert Ok(fields) =
    testing.json(
      res,
      decode.at(["errors"], decode.dict(decode.string, decode.dynamic)),
    )
  assert dict.keys(fields) == ["items.1.name"]
}

pub fn submitting_invalid_input_goes_back_with_errors_test() {
  let res =
    signup([#("email", json.string("nope")), #("age", json.int(30))])
    |> visit
    |> testing.send(signup_app())

  assert res.status == 302
  assert response.get_header(res, "location") == Ok("/signup")
  assert list.key_find(testing.cookies(res), "howdy_inertia_errors")
    |> result.is_ok
}

pub fn submitting_valid_input_runs_the_handler_test() {
  let res = signup(good()) |> visit |> testing.send(signup_app())

  assert res.status == 302
  assert response.get_header(res, "location") == Ok("/welcome/ann@example.com")
}
