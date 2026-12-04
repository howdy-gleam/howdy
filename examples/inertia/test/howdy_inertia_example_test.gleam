//// The app's pages, read with `howdy/inertia/testing`, without a server or
//// a browser. The browser tests in browser_test/ check what React makes of
//// them.

import gleam/dynamic/decode
import gleam/json
import gleam/option.{None}
import gleeunit
import howdy/flash
import howdy/inertia/testing as inertia_testing
import howdy/testing
import howdy_inertia_example as example

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn home_defers_the_contact_count_test() {
  let app = example.app(example.start_store())
  let page = testing.get("/") |> testing.send(app) |> inertia_testing.page

  assert page.component == "Home"
  assert inertia_testing.prop(page, "greeting", decode.string)
    == Ok("Howdy from Gleam")
  assert inertia_testing.deferred(page) == ["stats"]

  let page =
    inertia_testing.reload(page, only: ["stats"])
    |> testing.send(app)
    |> inertia_testing.page
  assert inertia_testing.prop(page, "stats.contacts", decode.int) == Ok(0)
}

pub fn feed_pages_through_posts_test() {
  let app = example.app(example.start_store())
  let page =
    testing.get("/feed?page=3") |> testing.send(app) |> inertia_testing.page

  assert inertia_testing.prop(page, "posts.data.0.title", decode.string)
    == Ok("Post 41")
  assert inertia_testing.prop(
      page,
      "posts.data",
      decode.list(decode.at(["id"], decode.int)),
    )
    == Ok([41, 42, 43, 44, 45])
  // The last page: InfiniteScroll stops asking for more.
  assert decode.run(
      page.object,
      decode.at(
        ["scrollProps", "posts", "nextPage"],
        decode.optional(decode.int),
      ),
    )
    == Ok(None)
}

pub fn invalid_contact_goes_back_with_errors_test() {
  let app = example.app(example.start_store())
  let form =
    testing.get("/contacts/new") |> testing.send(app) |> inertia_testing.page
  let res =
    testing.post(
      "/contacts",
      json.object([#("name", json.string("")), #("email", json.string("x"))]),
    )
    |> inertia_testing.from(form)
    |> testing.send(app)
  let page =
    inertia_testing.follow(res)
    |> inertia_testing.from(form)
    |> testing.send(app)
    |> inertia_testing.page

  assert page.component == "Contacts/Create"
  assert inertia_testing.errors(page)
    == [
      #("email", "must be a valid email address"),
      #("name", "must not be empty"),
    ]
}

pub fn valid_contact_is_saved_test() {
  let app = example.app(example.start_store())
  let form =
    testing.get("/contacts/new") |> testing.send(app) |> inertia_testing.page
  let res =
    testing.post(
      "/contacts",
      json.object([
        #("name", json.string("Ana")),
        #("email", json.string("ana@example.com")),
      ]),
    )
    |> inertia_testing.from(form)
    |> testing.send(app)
  let page =
    inertia_testing.follow(res)
    |> inertia_testing.from(form)
    |> testing.send(app)
    |> inertia_testing.page

  assert page.component == "Contacts/Index"
  assert inertia_testing.flash(page)
    == [flash.Message(flash.Success, "Saved Ana")]
  assert inertia_testing.prop(page, "contacts.0.email", decode.string)
    == Ok("ana@example.com")
}
