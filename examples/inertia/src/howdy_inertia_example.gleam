//// A small app with React pages served by howdy_inertia: a server-rendered
//// home page with a deferred prop, a feed that loads more as you scroll, an
//// order whose status updates live and that shows who else is viewing it,
//// and a contact form with validation
//// errors and a flash message.
////
//// The data lives in an in-memory store, so it starts fresh on each run.

import gleam/dynamic/decode
import gleam/erlang/process
import gleam/http/response.{type Response}
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/actor
import howdy
import howdy/body
import howdy/content.{type Content}
import howdy/controller.{type Context}
import howdy/cookie
import howdy/flash
import howdy/health
import howdy/inertia
import howdy/inertia/live
import howdy/inertia/typed
import howdy/query
import howdy/static
import howdy/validate
import howdy_inertia_example/pages.{type Contact, Contact}

pub fn main() {
  let store = start_store()
  let assert Ok(_) =
    app(store)
    |> howdy.bind(to: "127.0.0.1")
    |> howdy.listening(on: 8794)
    |> howdy.start
  process.sleep_forever()
}

/// A development secret. A real app reads its own from the environment.
const secret = "howdy-inertia-example-secret-not-for-production"

pub fn app(store: Store) -> howdy.App {
  let messages = flash.new(secret:)
  let pages =
    inertia.new(inertia.React, entry: "assets/app.tsx")
    |> inertia.title("Howdy Inertia")
    |> inertia.flash(messages)
    |> typed.share(pages.app_name(), fn(_ctx) { "Howdy Inertia" })
    |> inertia.ssr
    |> inertia.error_page("Error")

  howdy.new()
  |> howdy.middleware(inertia.middleware(pages))
  |> howdy.health_check(health.new())
  // The renderer gets an endpoint of its own: pages still work, rendered in
  // the browser, while it is down.
  |> howdy.health_check(
    health.new()
    |> health.at("/up/ssr")
    |> health.check("ssr", inertia.ssr_health_check(pages)),
  )
  |> howdy.controller(static.serve(at: "/build", from: "priv/static/build"))
  |> howdy.controller(routes(store, messages))
  // Paths no route matches get the error page too.
  |> howdy.not_found(fn(ctx) { controller.status(ctx, 404) })
}

fn routes(store: Store, messages: flash.Flash) -> controller.Controller {
  controller.new("/")
  |> controller.get("/", fn(ctx) { home(ctx, store) })
  |> controller.get("/feed", feed)
  |> controller.get("/orders/:id", fn(ctx) { order(ctx, store) })
  |> controller.post("/orders/:id/status", fn(ctx) { set_status(ctx, store) })
  |> controller.get("/contacts", fn(ctx) { contacts(ctx, store) })
  |> controller.get("/contacts/new", fn(ctx) {
    inertia.render(ctx, "Contacts/Create", [])
  })
  |> controller.post("/contacts", fn(ctx) {
    create_contact(ctx, store, messages)
  })
  |> controller.get("/inertia/live", fn(ctx) {
    // Visitors are guests, known by the name the order page gave them; a
    // real app says who signed in. Anyone may follow the example's orders;
    // a real app checks here that the person may see the order.
    use name <- cookie.string_or(ctx, "guest", default: guest_name())
    let member =
      live.member(id: name, info: json.object([#("name", json.string(name))]))
    live.socket_as(ctx, member, authorize: fn(channel) {
      case live.name(channel) {
        "orders." <> _ -> True
        _ -> False
      }
    })
  })
}

// -- Home --------------------------------------------------------------------

fn home(ctx: Context, store: Store) -> Response(Content) {
  inertia.page("Home")
  |> inertia.prop("greeting", json.string("Howdy from Gleam"))
  // The page reloads just `server.visits`; `server.name` stays as it was.
  |> inertia.computed("server", fn() {
    json.object([
      #("name", json.string("howdy")),
      #("visits", json.int(call(store, Visit))),
    ])
  })
  |> inertia.defer("stats", fn() {
    let contacts = list.length(call(store, AllContacts))
    json.object([#("contacts", json.int(contacts))])
  })
  |> inertia.respond(ctx)
}

// -- Feed --------------------------------------------------------------------

const posts = 45

const per_page = 20

fn feed(ctx: Context) -> Response(Content) {
  use page <- query.int_or(ctx, "page", default: 1)
  let last = { posts + per_page - 1 } / per_page
  let first = { page - 1 } * per_page + 1
  let ids = case page >= 1 && page <= last {
    True -> numbers(from: first, to: int.min(first + per_page - 1, posts))
    False -> []
  }
  inertia.page("Feed")
  |> inertia.prop(
    "posts",
    json.array(ids, fn(id) {
      json.object([
        #("id", json.int(id)),
        #("title", json.string("Post " <> int.to_string(id))),
      ])
    }),
  )
  |> inertia.scroll("posts", inertia.page_numbers(current: page, last:))
  // A post that comes again replaces its old copy instead of repeating.
  |> inertia.match_on("posts", "id")
  |> inertia.respond(ctx)
}

fn numbers(from first: Int, to last: Int) -> List(Int) {
  case first > last {
    True -> []
    False -> [first, ..numbers(from: first + 1, to: last)]
  }
}

// -- Orders ------------------------------------------------------------------

/// The order's channel. A presence channel knows who is listening, so the
/// page can show who else is viewing the order.
fn channel(id: String) -> live.Channel {
  live.presence("orders." <> id)
}

fn order(ctx: Context, store: Store) -> Response(Content) {
  let assert Ok(id) = controller.param(ctx, "id")
  use guest <- cookie.optional_string(ctx, "guest")
  let #(name, new) = case guest {
    Some(name) -> #(name, False)
    None -> #(guest_name(), True)
  }
  let res =
    inertia.page("Orders/Show")
    |> inertia.prop("id", json.string(id))
    |> inertia.prop("you", json.string(name))
    |> inertia.computed("status", fn() {
      json.string(call(store, GetStatus(id, _)))
    })
    |> inertia.live("status", on: [live.on(channel(id), ["StatusChanged"])])
    |> inertia.computed("viewers", fn() {
      json.preprocessed_array(live.members(channel(id)))
    })
    |> inertia.live("viewers", on: [
      live.on(channel(id), [live.joined, live.left]),
    ])
    |> inertia.respond(ctx)
  case new {
    True -> cookie.set(res, "guest", name, cookie.defaults())
    False -> res
  }
}

fn guest_name() -> String {
  "Guest " <> int.to_string(100 + int.random(900))
}

fn set_status(ctx: Context, store: Store) -> Response(Content) {
  let assert Ok(id) = controller.param(ctx, "id")
  use status <- body.json(ctx, decode.at(["status"], decode.string))
  actor.send(store, SetStatus(id, status))
  // Every other page showing the order reloads its status. The page that
  // asked already has it, from the redirect.
  live.broadcast_to_others(ctx, channel(id), "StatusChanged", [])
  inertia.back(ctx)
}

// -- Contacts ----------------------------------------------------------------

fn contacts(ctx: Context, store: Store) -> Response(Content) {
  // Typed: the compiler checks the contacts against pages.contacts, and the
  // React page gets ContactsIndexProps from the same declaration.
  typed.start(pages.contacts_index())
  |> typed.set(pages.contacts(), call(store, AllContacts))
  |> inertia.respond(ctx)
}

fn contact_decoder() -> decode.Decoder(Contact) {
  use name <- decode.optional_field("name", "", decode.string)
  use email <- decode.optional_field("email", "", decode.string)
  decode.success(Contact(name:, email:))
}

fn validate_contact(input: Contact) -> validate.Result(Contact) {
  use name <- validate.field("name", input.name, [
    validate.trim(),
    validate.not_empty(),
    validate.max_length(50),
  ])
  use email <- validate.field("email", input.email, [
    validate.trim(),
    validate.email(),
  ])
  validate.ok(Contact(name:, email:))
}

fn create_contact(
  ctx: Context,
  store: Store,
  messages: flash.Flash,
) -> Response(Content) {
  // useForm posts JSON.
  use input <- body.json(ctx, contact_decoder())
  // Back to the form with the errors, or, while the form is being filled
  // in, just whether the fields are valid so far.
  use contact <- inertia.validate(ctx, validate_contact(input))
  actor.send(store, AddContact(contact))
  inertia.redirect(ctx, to: "/contacts")
  |> flash.put(messages, flash.Success, "Saved " <> contact.name)
}

// -- The store ---------------------------------------------------------------

pub type Store =
  process.Subject(Message)

pub opaque type Message {
  AllContacts(reply: process.Subject(List(Contact)))
  AddContact(Contact)
  GetStatus(id: String, reply: process.Subject(String))
  SetStatus(id: String, status: String)
  Visit(reply: process.Subject(Int))
}

type State {
  State(contacts: List(Contact), statuses: List(#(String, String)), visits: Int)
}

pub fn start_store() -> Store {
  let assert Ok(started) =
    actor.new(State(contacts: [], statuses: [], visits: 0))
    |> actor.on_message(fn(state: State, message) {
      case message {
        AllContacts(reply) -> {
          process.send(reply, list.reverse(state.contacts))
          actor.continue(state)
        }
        AddContact(contact) ->
          actor.continue(State(..state, contacts: [contact, ..state.contacts]))
        GetStatus(id, reply) -> {
          let status = case list.key_find(state.statuses, id) {
            Ok(status) -> status
            Error(Nil) -> "placed"
          }
          process.send(reply, status)
          actor.continue(state)
        }
        SetStatus(id, status) ->
          actor.continue(
            State(..state, statuses: list.key_set(state.statuses, id, status)),
          )
        Visit(reply) -> {
          process.send(reply, state.visits + 1)
          actor.continue(State(..state, visits: state.visits + 1))
        }
      }
    })
    |> actor.start
  started.data
}

fn call(store: Store, message: fn(process.Subject(a)) -> Message) -> a {
  actor.call(store, waiting: 1000, sending: message)
}
