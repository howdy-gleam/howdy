//// Props that combine how they are sent with how the browser merges them.

import gleam/dynamic/decode
import gleam/http/response
import gleam/json
import gleam/option.{None}
import gleam/string
import howdy
import howdy/content
import howdy/controller
import howdy/inertia
import howdy/inertia/testing as inertia_testing
import howdy/testing

fn app() -> howdy.App {
  let pages =
    inertia.new(inertia.React, entry: "assets/app.tsx")
    |> inertia.build(directory: "build/howdy_inertia_test/none", at: "/build")
    |> inertia.hot_file("build/howdy_inertia_test/none/hot")
    |> inertia.version("v1")
  let users = json.array([#(1, "Ann"), #(2, "Bo")], user_json)
  howdy.new()
  |> howdy.middleware(inertia.middleware(pages))
  |> howdy.controller(
    controller.new("/")
    |> controller.get("/users", fn(ctx) {
      inertia.page("Users")
      |> inertia.defer("users", fn() { users })
      |> inertia.merge("users")
      |> inertia.match_on("users", "id")
      |> inertia.prop("recent", users)
      |> inertia.prepend("recent")
      |> inertia.match_on("recent", "id")
      |> inertia.prop(
        "thread",
        json.object([#("comments", json.array([#(1, "Hi")], user_json))]),
      )
      |> inertia.deep_merge("thread")
      |> inertia.match_on("thread", "comments.id")
      |> inertia.respond(ctx)
    })
    |> controller.get("/feed", fn(ctx) {
      inertia.page("Feed")
      |> inertia.defer("posts", fn() { users })
      |> inertia.scroll("posts", inertia.page_numbers(current: 1, last: 2))
      |> inertia.match_on("posts", "id")
      |> inertia.respond(ctx)
    })
    |> controller.get("/post", fn(ctx) {
      inertia.page("Post")
      |> inertia.meta("description", "Tips & \"tricks\" <b>")
      |> inertia.meta("og:title", "Howdy")
      |> inertia.head(
        "<link rel=\"canonical\" href=\"https://acme.test/post\">",
      )
      |> inertia.respond(ctx)
    })
    |> controller.get("/account", fn(ctx) {
      inertia.page("Account")
      |> inertia.prop(
        "auth",
        json.object([
          #(
            "user",
            json.object([
              #("name", json.string("Ann")),
              #("admin", json.bool(True)),
              #("permissions", json.array(["edit", "delete"], json.string)),
              #("score", json.float(1.5)),
              #("manager", json.null()),
            ]),
          ),
          #("team", json.object([#("name", json.string("Core"))])),
        ]),
      )
      |> inertia.prop("teams", json.array([1, 2], json.int))
      |> inertia.respond(ctx)
    })
    |> controller.get("/plans", fn(ctx) {
      inertia.page("Plans")
      |> inertia.defer("plans", fn() { json.array(["free"], json.string) })
      |> inertia.once("plans")
      |> inertia.optional("rates", fn() { json.int(5) })
      |> inertia.once_for("rates", seconds: 60)
      |> inertia.respond(ctx)
    }),
  )
}

fn user_json(user: #(Int, String)) -> json.Json {
  json.object([#("id", json.int(user.0)), #("name", json.string(user.1))])
}

fn field(page: inertia_testing.Page, name: String, decoder) {
  decode.run(page.object, decode.at([name], decoder))
}

fn strings() {
  decode.list(decode.string)
}

fn first_visit(path: String) -> inertia_testing.Page {
  testing.get(path) |> testing.send(app()) |> inertia_testing.page
}

pub fn a_deferred_prop_merges_by_id_when_it_arrives_test() {
  let page = first_visit("/users")
  assert inertia_testing.deferred(page) == ["users"]
  assert !inertia_testing.has(page, "users")

  let loaded =
    inertia_testing.reload(page, only: ["users"])
    |> testing.send(app())
    |> inertia_testing.page
  assert inertia_testing.prop(loaded, "users.1.name", decode.string) == Ok("Bo")
  assert field(loaded, "mergeProps", strings()) == Ok(["users"])
  assert field(loaded, "matchPropsOn", strings()) == Ok(["users.id"])
}

pub fn eager_props_merge_by_id_on_a_visit_test() {
  let page = first_visit("/users")
  let visit =
    testing.get("/users")
    |> inertia_testing.from(page)
    |> testing.send(app())
    |> inertia_testing.page

  assert field(visit, "prependProps", strings()) == Ok(["recent"])
  assert field(visit, "deepMergeProps", strings()) == Ok(["thread"])
  assert field(visit, "matchPropsOn", strings())
    == Ok(["recent.id", "thread.comments.id"])
}

pub fn a_reset_prop_neither_merges_nor_matches_test() {
  let page = first_visit("/users")
  let visit =
    inertia_testing.reload(page, only: ["recent"])
    |> testing.header("x-inertia-reset", "recent")
    |> testing.send(app())
    |> inertia_testing.page

  assert field(visit, "prependProps", strings()) |> option.from_result == None
  assert field(visit, "matchPropsOn", strings()) |> option.from_result == None
}

pub fn a_deferred_scroll_prop_arrives_as_a_page_of_results_test() {
  let page = first_visit("/feed")
  assert inertia_testing.deferred(page) == ["posts"]
  assert field(page, "scrollProps", decode.dynamic) |> option.from_result
    == None

  let loaded =
    inertia_testing.reload(page, only: ["posts"])
    |> testing.send(app())
    |> inertia_testing.page
  assert inertia_testing.prop(loaded, "posts.data.0.id", decode.int) == Ok(1)
  assert field(loaded, "mergeProps", strings()) == Ok(["posts.data"])
  assert field(loaded, "matchPropsOn", strings()) == Ok(["posts.data.id"])
  assert decode.run(
      loaded.object,
      decode.at(["scrollProps", "posts", "nextPage"], decode.int),
    )
    == Ok(2)
}

pub fn a_deferred_once_prop_is_not_deferred_again_once_kept_test() {
  let page = first_visit("/plans")
  assert inertia_testing.deferred(page) == ["plans"]

  let loaded =
    inertia_testing.reload(page, only: ["plans"])
    |> testing.send(app())
    |> inertia_testing.page
  assert inertia_testing.prop(loaded, "plans", decode.list(decode.string))
    == Ok(["free"])
  assert decode.run(
      loaded.object,
      decode.at(["onceProps", "plans", "prop"], decode.string),
    )
    == Ok("plans")

  // The next visit: the browser has the plans, so they are neither sent nor
  // deferred, and the page says to keep them.
  let next =
    testing.get("/plans")
    |> inertia_testing.from(page)
    |> testing.header("x-inertia-except-once-props", "plans")
    |> testing.send(app())
    |> inertia_testing.page
  assert !inertia_testing.has(next, "plans")
  assert inertia_testing.deferred(next) == []
  assert decode.run(
      next.object,
      decode.at(["onceProps", "plans", "prop"], decode.string),
    )
    == Ok("plans")
}

pub fn an_optional_once_prop_is_sent_when_asked_for_test() {
  let page = first_visit("/plans")
  assert !inertia_testing.has(page, "rates")

  let asked =
    inertia_testing.reload(page, only: ["rates"])
    |> testing.header("x-inertia-except-once-props", "rates")
    |> testing.send(app())
    |> inertia_testing.page
  // Named in the reload, so sent even though the browser had it.
  assert inertia_testing.prop(asked, "rates", decode.int) == Ok(5)
  let assert Ok(_) =
    decode.run(
      asked.object,
      decode.at(["onceProps", "rates", "expiresAt"], decode.int),
    )
}

pub fn a_modifier_needs_the_prop_first_test() {
  assert crashes(fn() { inertia.page("Users") |> inertia.merge("users") })
  assert crashes(fn() {
    inertia.page("Users")
    |> inertia.prop("users", json.null())
    |> inertia.match_on("user", "id")
  })
}

pub fn page_fails_on_a_redirect_test() {
  let res =
    response.new(302)
    |> response.set_header("location", "/login")
    |> response.set_body(content.Empty)
  assert crashes(fn() { inertia_testing.page(res) })
}

@external(erlang, "howdy_inertia_test_ffi", "crashes")
fn crashes(run: fn() -> a) -> Bool

// -- Nested partial reloads --------------------------------------------------

fn account() -> inertia_testing.Page {
  first_visit("/account")
}

pub fn only_a_nested_prop_sends_just_that_part_test() {
  let page =
    inertia_testing.reload(account(), only: ["auth.user.name"])
    |> testing.send(app())
    |> inertia_testing.page

  assert inertia_testing.prop(page, "auth.user.name", decode.string)
    == Ok("Ann")
  assert !inertia_testing.has(page, "auth.user.admin")
  assert !inertia_testing.has(page, "auth.team")
  assert !inertia_testing.has(page, "teams")
}

pub fn a_nested_object_is_sent_whole_with_every_kind_of_value_test() {
  let page =
    inertia_testing.reload(account(), only: ["auth.user"])
    |> testing.send(app())
    |> inertia_testing.page

  assert inertia_testing.prop(page, "auth.user.admin", decode.bool) == Ok(True)
  assert inertia_testing.prop(page, "auth.user.score", decode.float) == Ok(1.5)
  assert inertia_testing.prop(page, "auth.user.permissions.1", decode.string)
    == Ok("delete")
  assert inertia_testing.prop(
      page,
      "auth.user.manager",
      decode.optional(decode.string),
    )
    == Ok(None)
  assert !inertia_testing.has(page, "auth.team")
}

pub fn several_nested_props_and_whole_props_mix_test() {
  let page =
    inertia_testing.reload(account(), only: [
      "auth.team", "auth.user.name", "teams",
    ])
    |> testing.send(app())
    |> inertia_testing.page

  assert inertia_testing.prop(page, "auth.team.name", decode.string)
    == Ok("Core")
  assert inertia_testing.prop(page, "auth.user.name", decode.string)
    == Ok("Ann")
  assert !inertia_testing.has(page, "auth.user.admin")
  assert inertia_testing.prop(page, "teams", decode.list(decode.int))
    == Ok([1, 2])
}

pub fn naming_the_prop_itself_sends_all_of_it_test() {
  let page =
    inertia_testing.reload(account(), only: ["auth", "auth.user.name"])
    |> testing.send(app())
    |> inertia_testing.page

  assert inertia_testing.has(page, "auth.team.name")
  assert inertia_testing.has(page, "auth.user.admin")
}

pub fn except_a_nested_prop_leaves_out_just_that_part_test() {
  let page =
    inertia_testing.reload_except(account(), except: ["auth.user.permissions"])
    |> testing.send(app())
    |> inertia_testing.page

  assert !inertia_testing.has(page, "auth.user.permissions")
  assert inertia_testing.prop(page, "auth.user.name", decode.string)
    == Ok("Ann")
  assert inertia_testing.has(page, "auth.team.name")
  assert inertia_testing.has(page, "teams")
}

pub fn a_path_into_a_list_keeps_the_list_whole_test() {
  let page =
    inertia_testing.reload(account(), only: ["auth.user.permissions.0"])
    |> testing.send(app())
    |> inertia_testing.page

  assert inertia_testing.prop(
      page,
      "auth.user.permissions",
      decode.list(decode.string),
    )
    == Ok(["edit", "delete"])
  assert !inertia_testing.has(page, "auth.user.name")
}

pub fn a_full_visit_sends_everything_test() {
  let page = account()
  assert inertia_testing.has(page, "auth.user.permissions")
  assert inertia_testing.has(page, "auth.team.name")
}

// -- The document's head -----------------------------------------------------

pub fn meta_tags_go_in_the_head_escaped_test() {
  let html = testing.get("/post") |> testing.send(app()) |> testing.text

  assert string.contains(
    html,
    "<meta name=\"description\" content=\"Tips &amp; &quot;tricks&quot; &lt;b&gt;\">",
  )
  assert string.contains(html, "<meta property=\"og:title\" content=\"Howdy\">")
  assert string.contains(
    html,
    "<link rel=\"canonical\" href=\"https://acme.test/post\">",
  )
  let assert Ok(#(head, _)) = string.split_once(html, "</head>")
  assert string.contains(head, "og:title")
}

pub fn inertia_visits_carry_no_head_tags_test() {
  let page = first_visit("/post")
  let res =
    testing.get("/post")
    |> inertia_testing.from(page)
    |> testing.send(app())

  assert !string.contains(testing.text(res), "og:title")
}
