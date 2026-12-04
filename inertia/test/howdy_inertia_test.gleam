import gleam/http/response
import gleam/json
import gleam/list
import gleam/string
import gleeunit
import howdy
import howdy/content
import howdy/controller
import howdy/flash
import howdy/inertia
import howdy/problem
import howdy/service
import howdy/testing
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
    |> controller.get("/dashboard", fn(ctx) {
      inertia.page("Dashboard")
      |> inertia.prop("name", json.string("Ann"))
      |> inertia.computed("count", fn() { json.int(3) })
      |> inertia.optional("report", fn() { json.string("big") })
      |> inertia.always("now", json.int(12))
      |> inertia.defer("stats", fn() { json.int(1) })
      |> inertia.defer_in("feed", group: "slow", value: fn() { json.int(2) })
      |> inertia.merge("posts", json.array([1, 2], json.int))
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
