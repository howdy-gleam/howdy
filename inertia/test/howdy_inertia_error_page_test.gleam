import gleam/dynamic/decode
import gleam/http/response
import gleam/json
import gleam/string
import howdy
import howdy/controller
import howdy/inertia
import howdy/inertia/testing as inertia_testing
import howdy/testing

fn pages() -> inertia.Inertia {
  inertia.new(inertia.React, entry: "assets/app.tsx")
  |> inertia.build(directory: "build/howdy_inertia_test/none", at: "/build")
  |> inertia.hot_file("build/howdy_inertia_test/none/hot")
  |> inertia.version("v1")
  |> inertia.share(fn(_) { [#("app", json.string("Acme"))] })
}

fn app(pages: inertia.Inertia) -> howdy.App {
  howdy.new()
  |> howdy.middleware(inertia.middleware(pages))
  |> howdy.controller(
    controller.new("/")
    |> controller.get("/home", fn(ctx) { inertia.render(ctx, "Home", []) })
    |> controller.get("/boom", fn(_ctx) { panic as "the database is down" })
    |> controller.get("/admin", fn(ctx) { controller.status(ctx, 403) })
    |> controller.get("/busy", fn(ctx) {
      controller.status(ctx, 503) |> response.set_header("retry-after", "30")
    })
    |> controller.get("/teapot", fn(ctx) { controller.status(ctx, 418) })
    |> controller.get("/users/9", fn(ctx) {
      inertia.render(ctx, "Users/Missing", [#("id", json.int(9))])
      |> controller.with_status(404)
    })
    |> controller.post("/orders", fn(_ctx) { panic as "no stock table" }),
  )
  // Requests no route matches reach the middleware through this.
  |> howdy.not_found(fn(ctx) { controller.status(ctx, 404) })
}

fn with_error_page() -> howdy.App {
  app(pages() |> inertia.error_page("Error"))
}

/// An Inertia visit from the home page, as a link followed there makes.
fn visit(path: String, app: howdy.App) {
  let home = testing.get("/home") |> testing.send(app) |> inertia_testing.page
  testing.get(path) |> inertia_testing.from(home)
}

fn browser(path: String) {
  testing.get(path)
  |> testing.header("accept", "text/html,application/xhtml+xml,*/*;q=0.8")
}

pub fn a_missing_page_shows_the_error_page_on_a_visit_test() {
  let app = with_error_page()
  let res = visit("/nowhere", app) |> testing.send(app)
  let page = inertia_testing.page(res)

  assert res.status == 404
  assert response.get_header(res, "x-inertia") == Ok("true")
  assert page.component == "Error"
  assert inertia_testing.prop(page, "status", decode.int) == Ok(404)
  assert inertia_testing.prop(page, "app", decode.string) == Ok("Acme")
}

pub fn a_missing_page_shows_the_error_page_when_loaded_test() {
  let res = browser("/nowhere") |> testing.send(with_error_page())

  assert res.status == 404
  assert string.contains(testing.text(res), "<!doctype html>")
  assert inertia_testing.page(res).component == "Error"
}

pub fn a_crash_shows_the_error_page_test() {
  let app = with_error_page()
  let res = visit("/boom", app) |> testing.send(app)

  assert res.status == 500
  let page = inertia_testing.page(res)
  assert page.component == "Error"
  assert inertia_testing.prop(page, "status", decode.int) == Ok(500)
}

pub fn a_crash_after_a_form_post_shows_the_error_page_test() {
  let app = with_error_page()
  let home = testing.get("/home") |> testing.send(app) |> inertia_testing.page
  let res =
    testing.post("/orders", json.object([]))
    |> inertia_testing.from(home)
    |> testing.send(app)

  assert res.status == 500
  assert inertia_testing.page(res).component == "Error"
}

pub fn forbidden_and_unavailable_show_the_error_page_test() {
  let app = with_error_page()

  let res = visit("/admin", app) |> testing.send(app)
  assert res.status == 403
  assert inertia_testing.prop(inertia_testing.page(res), "status", decode.int)
    == Ok(403)

  let res = visit("/busy", app) |> testing.send(app)
  assert res.status == 503
  assert response.get_header(res, "retry-after") == Ok("30")
  assert inertia_testing.page(res).component == "Error"
}

pub fn other_statuses_are_left_alone_test() {
  let app = with_error_page()
  let res = visit("/teapot", app) |> testing.send(app)

  assert res.status == 418
  assert response.get_header(res, "x-inertia") == Error(Nil)
}

pub fn a_page_of_the_handlers_own_is_kept_test() {
  let app = with_error_page()
  let res = visit("/users/9", app) |> testing.send(app)

  assert res.status == 404
  assert inertia_testing.page(res).component == "Users/Missing"
}

pub fn requests_for_json_get_the_error_itself_test() {
  let res =
    testing.get("/nowhere")
    |> testing.header("accept", "application/json")
    |> testing.send(with_error_page())

  assert res.status == 404
  assert !string.contains(testing.text(res), "\"component\"")
}

pub fn without_an_error_page_nothing_changes_test() {
  let app = app(pages())
  let res = visit("/nowhere", app) |> testing.send(app)

  assert res.status == 404
  assert response.get_header(res, "x-inertia") == Error(Nil)
}
