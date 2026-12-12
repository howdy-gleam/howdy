import gleam/dict
import gleam/dynamic/decode
import gleam/json
import howdy
import howdy/controller
import howdy/flash
import howdy/inertia
import howdy/inertia/testing as inertia_testing
import howdy/problem
import howdy/service
import howdy/testing

const secret = "0123456789abcdef0123456789abcdef"

fn app() -> howdy.App {
  let messages = flash.new(secret:)
  let pages =
    inertia.new(inertia.React, entry: "assets/app.tsx")
    |> inertia.build(directory: "build/howdy_inertia_test/none", at: "/build")
    |> inertia.hot_file("build/howdy_inertia_test/none/hot")
    |> inertia.version("v1")
    |> inertia.flash(messages)
    |> inertia.share(fn(_) { [#("app", json.string("Acme"))] })
  howdy.new()
  |> howdy.middleware(inertia.middleware(pages))
  |> howdy.controller(
    controller.new("/")
    |> controller.get("/users/1", fn(ctx) {
      inertia.page("Users/Show")
      |> inertia.prop(
        "user",
        json.object([
          #("name", json.string("Ann </script>")),
          #("roles", json.array(["admin", "editor"], json.string)),
        ]),
      )
      |> inertia.defer("activity", fn() { json.array([1, 2], json.int) })
      |> inertia.defer_in("stats", group: "slow", value: fn() { json.int(7) })
      |> inertia.prop("posts", json.array([1], json.int))
      |> inertia.merge("posts")
      |> inertia.respond(ctx)
    })
    |> controller.get("/users/new", fn(ctx) {
      inertia.render(ctx, "Users/New", [])
    })
    |> controller.post("/users", fn(ctx) {
      inertia.back(ctx)
      |> inertia.with_errors(ctx, [
        service.FieldError("name", problem.Blank),
        service.FieldError("email", problem.NotEmail),
      ])
    })
    |> controller.post("/users/saved", fn(ctx) {
      inertia.redirect(ctx, to: "/users/1")
      |> flash.put(messages, flash.Success, "Saved")
    }),
  )
}

pub fn reads_the_page_of_a_first_visit_test() {
  let page =
    testing.get("/users/1") |> testing.send(app()) |> inertia_testing.page

  assert page.component == "Users/Show"
  assert page.url == "/users/1"
  assert page.version == "v1"
  assert inertia_testing.prop(page, "app", decode.string) == Ok("Acme")
  assert inertia_testing.prop(page, "user.name", decode.string)
    == Ok("Ann </script>")
  assert inertia_testing.prop(page, "user.roles.1", decode.string)
    == Ok("editor")
  assert inertia_testing.prop(page, "user.roles", decode.list(decode.string))
    == Ok(["admin", "editor"])
}

pub fn reads_the_page_of_an_inertia_visit_test() {
  let app = app()
  let first =
    testing.get("/users/new") |> testing.send(app) |> inertia_testing.page
  let page =
    testing.get("/users/1")
    |> inertia_testing.from(first)
    |> testing.send(app)
    |> inertia_testing.page

  assert page.component == "Users/Show"
  assert inertia_testing.has(page, "user.name")
}

pub fn says_what_is_missing_test() {
  let page =
    testing.get("/users/1") |> testing.send(app()) |> inertia_testing.page

  assert !inertia_testing.has(page, "user.email")
  assert !inertia_testing.has(page, "user.roles.2")
  assert !inertia_testing.has(page, "activity")
  assert inertia_testing.prop(page, "user.email", decode.string)
    == Error("the page has no prop user.email")
  let assert Error(_) = inertia_testing.prop(page, "user.name", decode.int)
}

pub fn loads_deferred_props_test() {
  let app = app()
  let page =
    testing.get("/users/1") |> testing.send(app) |> inertia_testing.page
  assert inertia_testing.deferred(page) == ["activity", "stats"]

  let loaded =
    inertia_testing.reload(page, only: inertia_testing.deferred(page))
    |> testing.send(app)
    |> inertia_testing.page
  assert inertia_testing.prop(loaded, "activity", decode.list(decode.int))
    == Ok([1, 2])
  assert inertia_testing.prop(loaded, "stats", decode.int) == Ok(7)
  assert !inertia_testing.has(loaded, "user")
}

pub fn reloads_all_but_some_props_test() {
  let app = app()
  let page =
    testing.get("/users/1") |> testing.send(app) |> inertia_testing.page
  let reloaded =
    inertia_testing.reload_except(page, except: ["user"])
    |> testing.send(app)
    |> inertia_testing.page

  assert !inertia_testing.has(reloaded, "user")
  assert inertia_testing.has(reloaded, "posts")
}

pub fn reads_the_rest_of_the_page_object_test() {
  let page =
    testing.get("/users/1") |> testing.send(app()) |> inertia_testing.page

  assert decode.run(
      page.object,
      decode.at(["mergeProps"], decode.list(decode.string)),
    )
    == Ok(["posts"])
  assert dict.has_key(page.props, "errors")
}

pub fn follows_a_redirect_back_with_errors_test() {
  let app = app()
  let form =
    testing.get("/users/new") |> testing.send(app) |> inertia_testing.page
  let res =
    testing.post("/users", json.object([]))
    |> inertia_testing.from(form)
    |> testing.send(app)
  let page =
    inertia_testing.follow(res)
    |> inertia_testing.from(form)
    |> testing.send(app)
    |> inertia_testing.page

  assert page.component == "Users/New"
  assert inertia_testing.errors(page)
    == [
      #("email", "must be a valid email address"),
      #("name", "must not be empty"),
    ]
}

pub fn follows_a_redirect_with_a_flash_message_test() {
  let app = app()
  let form =
    testing.get("/users/new") |> testing.send(app) |> inertia_testing.page
  let res =
    testing.post("/users/saved", json.object([]))
    |> inertia_testing.from(form)
    |> testing.send(app)
  let page =
    inertia_testing.follow(res) |> testing.send(app) |> inertia_testing.page

  assert page.component == "Users/Show"
  assert inertia_testing.flash(page) == [flash.Message(flash.Success, "Saved")]
  assert inertia_testing.errors(page) == []
  assert inertia_testing.deferred(page) == ["activity", "stats"]
}
