//// Props typed by schemas, and the TypeScript written from them.

import gleam/dynamic/decode
import gleam/option.{type Option, None, Some}
import gleam/string
import howdy
import howdy/controller
import howdy/inertia
import howdy/inertia/testing as inertia_testing
import howdy/inertia/typed
import howdy/schema.{type Schema}
import howdy/testing

pub type User {
  User(id: Int, name: String, nickname: Option(String))
}

fn user() -> Schema(User) {
  {
    use id <- schema.field("id", schema.int(), fn(user: User) { user.id })
    use name <- schema.field("name", schema.string(), fn(user: User) {
      user.name
    })
    use nickname <- schema.optional_field(
      "nickname",
      schema.string(),
      fn(user: User) { user.nickname },
    )
    schema.success(User(id:, name:, nickname:))
  }
  |> schema.named("User")
}

// -- Declarations, as an app's pages module has them -------------------------

fn profile() -> typed.Prop(User, typed.Sent) {
  typed.prop("user", user())
}

fn friends() -> typed.Prop(List(User), typed.Later) {
  typed.later("friends", schema.list(user()))
}

fn visits() -> typed.Prop(Int, typed.Sent) {
  typed.prop("visits", schema.int())
}

fn posts() -> typed.Prop(List(String), typed.Later) {
  typed.later("posts", schema.list(schema.string())) |> typed.paginated
}

fn current_user() -> typed.Prop(Option(User), typed.Sent) {
  typed.prop("auth", schema.nullable(user()))
}

fn users_show() -> typed.Page {
  typed.page("Users/Show", [
    typed.declare(profile()),
    typed.declare(friends()),
    typed.declare(visits()),
  ])
}

fn feed() -> typed.Page {
  typed.page("Feed", [typed.declare(posts())])
}

// -- The app -----------------------------------------------------------------

const ann = User(id: 1, name: "Ann", nickname: Some("annie"))

const bo = User(id: 2, name: "Bo", nickname: None)

fn app() -> howdy.App {
  let pages =
    inertia.new(inertia.React, entry: "assets/app.tsx")
    |> inertia.build(directory: "build/howdy_inertia_test/none", at: "/build")
    |> inertia.hot_file("build/howdy_inertia_test/none/hot")
    |> inertia.version("v1")
    |> typed.share(current_user(), fn(_) { Some(bo) })
  howdy.new()
  |> howdy.middleware(inertia.middleware(pages))
  |> howdy.controller(
    controller.new("/")
    |> controller.get("/users/1", fn(ctx) {
      typed.start(users_show())
      |> typed.set(profile(), ann)
      |> typed.defer(friends(), fn() { [bo] })
      |> typed.computed(visits(), fn() { 7 })
      |> inertia.respond(ctx)
    })
    |> controller.get("/feed", fn(ctx) {
      typed.start(feed())
      |> typed.defer(posts(), fn() { ["a", "b"] })
      |> inertia.scroll("posts", inertia.page_numbers(current: 1, last: 1))
      |> inertia.respond(ctx)
    })
    |> controller.get("/broken-feed", fn(ctx) {
      typed.start(feed())
      |> typed.defer(posts(), fn() { ["a"] })
      |> inertia.respond(ctx)
    }),
  )
}

fn user_decoder() -> decode.Decoder(User) {
  schema.decoder(user())
}

pub fn typed_props_are_sent_as_their_schemas_encode_test() {
  let page =
    testing.get("/users/1") |> testing.send(app()) |> inertia_testing.page
  assert page.component == "Users/Show"
  assert inertia_testing.prop(page, "user", user_decoder()) == Ok(ann)
  assert inertia_testing.prop(page, "visits", decode.int) == Ok(7)
  assert inertia_testing.prop(page, "auth", decode.optional(user_decoder()))
    == Ok(Some(bo))
  // The later prop comes after the page.
  assert inertia_testing.deferred(page) == ["friends"]
  assert !inertia_testing.has(page, "friends")
  let page =
    inertia_testing.reload(page, only: ["friends"])
    |> testing.send(app())
    |> inertia_testing.page
  assert inertia_testing.prop(page, "friends", decode.list(user_decoder()))
    == Ok([bo])
}

pub fn paginated_props_are_scrolled_test() {
  let page = testing.get("/feed") |> testing.send(app()) |> inertia_testing.page
  let page =
    inertia_testing.reload(page, only: ["posts"])
    |> testing.send(app())
    |> inertia_testing.page
  assert inertia_testing.prop(page, "posts.data", decode.list(decode.string))
    == Ok(["a", "b"])
}

pub fn a_paginated_prop_without_scroll_is_refused_test() {
  assert crashes(fn() { testing.get("/broken-feed") |> testing.send(app()) })
}

@external(erlang, "howdy_inertia_test_ffi", "crashes")
fn crashes(run: fn() -> a) -> Bool

// -- TypeScript --------------------------------------------------------------

pub fn typescript_test() {
  let text =
    typed.typescript(shared: [typed.declare(current_user())], pages: [
      users_show(),
      feed(),
    ])
  assert text
    == "// Written by howdy/inertia/typed from the app's page declarations.
// Do not edit: change the declarations and write it again.

export type FlashMessage = {
  level: \"info\" | \"success\" | \"danger\"
  text: string
}

export type User = {
  id: number
  name: string
  nickname?: string
}

export type UsersShowProps = {
  user: User
  friends?: User[]
  visits: number
}

export type FeedProps = {
  posts?: {
    data: string[]
  }
}

export type SharedProps = {
  auth: User | null
}

export type Pages = {
  \"Users/Show\": UsersShowProps
  \"Feed\": FeedProps
}

declare module '@inertiajs/core' {
  interface InertiaConfig {
    sharedPageProps: SharedProps
    flashDataType: { messages?: FlashMessage[] }
    errorValueType: string
  }
}
"
    as text
}

pub fn page_type_names_test() {
  let text =
    typed.typescript(shared: [], pages: [
      typed.page("admin/user-accounts/Edit", []),
    ])
  assert string.contains(text, "export type AdminUserAccountsEditProps = ")
  assert string.contains(
    text,
    "export type SharedProps = Record<string, never>",
  )
}

pub fn clashing_names_panic_test() {
  let other = typed.prop("user", schema.string() |> schema.named("User"))
  assert crashes(fn() {
    typed.typescript(shared: [typed.declare(other)], pages: [users_show()])
  })
}
