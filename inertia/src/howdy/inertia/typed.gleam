//// Props described by `howdy/schema` schemas, so the compiler checks the
//// values a controller sends and the frontend gets TypeScript types for
//// them, written from the same declarations.
////
//// This sits beside the props that take `Json`: use it for some pages, all
//// of them or none.
////
//// Declare a page's props once, in a module the controller and the types
//// both use:
////
//// ```gleam
//// // src/app/pages/users_show.gleam
//// import howdy/inertia/typed
////
//// pub fn user() -> typed.Prop(User, typed.Sent) {
////   typed.prop("user", user.schema())
//// }
////
//// pub fn activity() -> typed.Prop(List(Event), typed.Later) {
////   typed.later("activity", schema.list(event.schema()))
//// }
////
//// pub fn page() -> typed.Page {
////   typed.page("Users/Show", [typed.declare(user()), typed.declare(activity())])
//// }
//// ```
////
//// Send them with the functions here, then anything from `howdy/inertia`:
////
//// ```gleam
//// typed.start(users_show.page())
//// |> typed.set(users_show.user(), user)
//// |> typed.defer(users_show.activity(), fn() { events.recent(db, user.id) })
//// |> inertia.merge("activity")
//// |> inertia.respond(ctx)
//// ```
////
//// and write the types with `write`, from a module of the app's own:
////
//// ```gleam
//// // src/app/inertia_types.gleam
//// pub fn main() {
////   typed.write("assets/types/inertia.d.ts", shared: [typed.declare(auth())], pages: [
////     users_show.page(),
////   ])
//// }
//// ```
////
//// A `Sent` prop is on the page from the start; a `Later` one comes after,
//// deferred or when a reload asks for it, so its TypeScript type is
//// optional. The compiler keeps the two apart: `defer` takes only a `Later`
//// prop, and `set` only a `Sent` one.

import argv
import gleam/io
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import howdy/controller.{type Context}
import howdy/flash
import howdy/inertia.{type Inertia}
import howdy/schema.{type Schema}
import howdy/schema/typescript
import simplifile

/// A prop on the page from the start: sent with `set`, `computed` or
/// `always`.
pub type Sent

/// A prop that comes after the page: sent with `defer`, `defer_in` or
/// `optional`.
pub type Later

/// A prop's key and schema, and whether it is `Sent` or `Later`.
pub opaque type Prop(a, when) {
  Prop(key: String, schema: Schema(a), later: Bool, paginated: Bool)
}

/// A prop on the page from the start.
pub fn prop(key: String, schema: Schema(a)) -> Prop(a, Sent) {
  Prop(key:, schema:, later: False, paginated: False)
}

/// A prop that comes after the page: deferred, or sent when a reload asks
/// for it.
pub fn later(key: String, schema: Schema(a)) -> Prop(a, Later) {
  Prop(key:, schema:, later: True, paginated: False)
}

/// A page of results for Inertia's `InfiniteScroll`, typed as
/// `{ data: T[] }`. Send it with `inertia.scroll` too; a page that does not
/// is refused when it responds.
pub fn paginated(prop: Prop(List(a), when)) -> Prop(List(a), when) {
  Prop(..prop, paginated: True)
}

/// The prop's key, for the functions in `howdy/inertia` that take one.
pub fn key(prop: Prop(a, when)) -> String {
  prop.key
}

// -- Sending -----------------------------------------------------------------

/// Start the page a declaration describes.
pub fn start(page: Page) -> inertia.Page {
  inertia.page(page.component)
}

/// `inertia.prop`, with a value of the prop's type.
pub fn set(page: inertia.Page, prop: Prop(a, Sent), value: a) -> inertia.Page {
  inertia.prop(page, prop.key, schema.to_json(value, prop.schema))
  |> mark(prop)
}

/// `inertia.computed`, with a value of the prop's type.
pub fn computed(
  page: inertia.Page,
  prop: Prop(a, Sent),
  value: fn() -> a,
) -> inertia.Page {
  inertia.computed(page, prop.key, fn() { schema.to_json(value(), prop.schema) })
  |> mark(prop)
}

/// `inertia.always`, with a value of the prop's type.
pub fn always(
  page: inertia.Page,
  prop: Prop(a, Sent),
  value: a,
) -> inertia.Page {
  inertia.always(page, prop.key, schema.to_json(value, prop.schema))
  |> mark(prop)
}

/// `inertia.defer`, with a value of the prop's type.
pub fn defer(
  page: inertia.Page,
  prop: Prop(a, Later),
  value: fn() -> a,
) -> inertia.Page {
  inertia.defer(page, prop.key, fn() { schema.to_json(value(), prop.schema) })
  |> mark(prop)
}

/// `inertia.defer_in`, with a value of the prop's type.
pub fn defer_in(
  page: inertia.Page,
  prop: Prop(a, Later),
  group group: String,
  value value: fn() -> a,
) -> inertia.Page {
  inertia.defer_in(page, prop.key, group:, value: fn() {
    schema.to_json(value(), prop.schema)
  })
  |> mark(prop)
}

/// `inertia.optional`, with a value of the prop's type.
pub fn optional(
  page: inertia.Page,
  prop: Prop(a, Later),
  value: fn() -> a,
) -> inertia.Page {
  inertia.optional(page, prop.key, fn() { schema.to_json(value(), prop.schema) })
  |> mark(prop)
}

fn mark(page: inertia.Page, prop: Prop(a, when)) -> inertia.Page {
  case prop.paginated {
    True -> inertia.declare_paginated(page, prop.key)
    False -> page
  }
}

/// `inertia.share` for one typed prop, which every page gets. List it in
/// `write`'s `shared` to type it in the browser.
pub fn share(
  config: Inertia,
  prop: Prop(a, Sent),
  value: fn(Context) -> a,
) -> Inertia {
  inertia.share(config, fn(ctx) {
    [#(prop.key, schema.to_json(value(ctx), prop.schema))]
  })
}

/// `inertia.share_once` for one typed prop.
pub fn share_once(
  config: Inertia,
  prop: Prop(a, Sent),
  value: fn(Context) -> a,
) -> Inertia {
  inertia.share_once(config, prop.key, fn(ctx) {
    schema.to_json(value(ctx), prop.schema)
  })
}

// -- Declaring ---------------------------------------------------------------

/// A prop in a page's declaration, its value type set aside so props of
/// different types share a list.
pub opaque type Declared {
  Declared(field: typescript.Field)
}

/// A prop, for `page` or `write`'s `shared`.
pub fn declare(prop: Prop(a, when)) -> Declared {
  let node = case prop.paginated {
    True -> schema.node(data(prop.schema))
    False -> schema.node(prop.schema)
  }
  Declared(field: case prop.later {
    True -> typescript.optional_field(prop.key, node)
    False -> typescript.field(prop.key, node)
  })
}

/// A paginated prop as it is sent, `{"data": items}`.
fn data(items: Schema(a)) -> Schema(a) {
  use data <- schema.field("data", items, fn(items) { items })
  schema.success(data)
}

/// A page component and the props it takes.
pub opaque type Page {
  Page(component: String, props: List(Declared))
}

/// Declare the props of `component`, such as `"Users/Show"`. Its type is
/// `UsersShowProps`.
pub fn page(component: String, props: List(Declared)) -> Page {
  Page(component:, props:)
}

// -- Writing the types -------------------------------------------------------

/// The TypeScript for the pages and shared props: a `<Name>Props` type for
/// each page, such as `UsersShowProps`, the named schemas they use,
/// `SharedProps`, `Pages` from each component to its props, and Inertia's
/// `InertiaConfig`, which types `usePage().props`, flash data and form
/// errors in React, Vue and Svelte alike.
///
/// Panics if two different types end up with one name.
pub fn typescript(
  shared shared: List(Declared),
  pages pages: List(Page),
) -> String {
  let declared = {
    use declarations <- result.try(
      typescript.new()
      |> typescript.declare("FlashMessage", schema.node(flash_message())),
    )
    use declarations <- result.try(
      list.try_fold(pages, declarations, fn(declarations, page) {
        typescript.declare_object(
          declarations,
          props_name(page.component),
          list.map(page.props, fn(declared) { declared.field }),
        )
      }),
    )
    typescript.declare_object(
      declarations,
      "SharedProps",
      list.map(shared, fn(declared) { declared.field }),
    )
  }
  let declarations = case declared {
    Ok(declarations) -> declarations
    Error(schema.NameClash(name:)) ->
      panic as {
        "howdy/inertia/typed: two different types are named "
        <> name
        <> "; rename a schema with schema.named, or a page"
      }
  }
  let pages_type = case pages {
    [] -> "export type Pages = Record<string, never>\n"
    _ ->
      "export type Pages = {\n"
      <> string.concat(
        list.map(pages, fn(page) {
          "  "
          <> json.to_string(json.string(page.component))
          <> ": "
          <> props_name(page.component)
          <> "\n"
        }),
      )
      <> "}\n"
  }
  string.join(
    [
      "// Written by howdy/inertia/typed from the app's page declarations.\n// Do not edit: change the declarations and write it again.\n",
      typescript.to_string(declarations),
      pages_type,
      "declare module '@inertiajs/core' {
  interface InertiaConfig {
    sharedPageProps: SharedProps
    flashDataType: { messages?: FlashMessage[] }
    errorValueType: string
  }
}
",
    ],
    "\n",
  )
}

/// Write `typescript` to `path`. Run with `--check` to only compare, and
/// exit with status 1 if the file is out of date, as in CI:
///
/// ```sh
/// gleam run -m app/inertia_types            # write
/// gleam run -m app/inertia_types -- --check # check
/// ```
pub fn write(
  path: String,
  shared shared: List(Declared),
  pages pages: List(Page),
) -> Nil {
  let text = typescript(shared:, pages:)
  let current = simplifile.read(path) |> result.unwrap("")
  case argv.load().arguments, current == text {
    ["--check"], True -> io.println(path <> " is up to date")
    ["--check"], False -> {
      io.println_error(
        path <> " is out of date: run this module again without --check",
      )
      halt(1)
    }
    _, True -> io.println("  unchanged  " <> path)
    _, False -> {
      let directory = case string.split(path, "/") |> list.reverse {
        [_, ..parents] -> list.reverse(parents) |> string.join("/")
        [] -> ""
      }
      let assert Ok(_) = case directory {
        "" -> Ok(Nil)
        directory -> simplifile.create_directory_all(directory)
      }
      let assert Ok(_) = simplifile.write(path, text)
      io.println("  wrote  " <> path)
    }
  }
}

@external(erlang, "erlang", "halt")
fn halt(status: Int) -> Nil

/// `"Users/Show"` is `UsersShowProps`.
fn props_name(component: String) -> String {
  component
  |> string.to_graphemes
  |> list.map(fn(char) {
    case is_alphanumeric(char) {
      True -> char
      False -> " "
    }
  })
  |> string.concat
  |> string.split(" ")
  |> list.map(fn(word) {
    case string.pop_grapheme(word) {
      Ok(#(first, rest)) -> string.uppercase(first) <> rest
      Error(Nil) -> ""
    }
  })
  |> string.concat
  <> "Props"
}

fn is_alphanumeric(char: String) -> Bool {
  string.contains(
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789",
    char,
  )
}

/// A flash message as `inertia.flash` sends it.
fn flash_message() -> Schema(flash.Message) {
  let level =
    schema.enum([flash.Info, flash.Success, flash.Danger], fn(level) {
      case level {
        flash.Info -> "info"
        flash.Success -> "success"
        flash.Danger -> "danger"
      }
    })
  use level <- schema.field("level", level, fn(message: flash.Message) {
    message.level
  })
  use text <- schema.field("text", schema.string(), fn(message: flash.Message) {
    message.text
  })
  schema.success(flash.Message(level:, text:))
}
