//// Live props: props the browser reloads, or is sent new values for, when
//// something happens on the server, delivered over a howdy WebSocket.
////
//// A page says which channel and events a prop listens to:
////
//// ```gleam
//// inertia.page("Orders/Show")
//// |> inertia.prop("order", order_json(order))
//// |> inertia.live("order", on: [live.on(live.private("orders." <> id), ["OrderUpdated"])])
//// |> inertia.respond(ctx)
//// ```
////
//// The app serves the socket the browser listens on:
////
//// ```gleam
//// controller.get("/inertia/live", fn(ctx) {
////   live.socket(ctx, authorize: fn(channel) { can_see(ctx, channel) })
//// })
//// ```
////
//// and broadcasts when the data changes, from a handler, a job or anywhere
//// else in the app:
////
//// ```gleam
//// live.broadcast(live.private("orders." <> id), "OrderUpdated", [])
//// ```
////
//// Every page listening reloads its `order` prop. Pass props to send their
//// new values with the event and spare the reload, but only values every
//// listener on the channel may see.

import gleam/dynamic/decode
import gleam/http/request
import gleam/http/response.{type Response}
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import howdy/content.{type Content}
import howdy/controller.{type GuardedContext}
import howdy/websocket
import howdy/websocket/channel as topics

/// A channel the browser listens on. Anyone may listen on a public one; a
/// private one only when the socket's `authorize` agrees.
pub opaque type Channel {
  Channel(name: String, private: Bool)
}

/// A channel anyone may listen on, such as `"stats"`.
pub fn public(name: String) -> Channel {
  Channel(name:, private: False)
}

/// A channel only those `authorize` allows may listen on, such as
/// `"orders.42"` for the people who can see order 42.
pub fn private(name: String) -> Channel {
  Channel(name:, private: True)
}

/// The channel's name, as given to `public` or `private`.
pub fn name(channel: Channel) -> String {
  channel.name
}

/// Whether listening needs `authorize` to agree.
pub fn is_private(channel: Channel) -> Bool {
  channel.private
}

/// Events on one channel that a live prop reloads on. Build with `on`.
pub opaque type Listener {
  Listener(channel: Channel, events: List(String))
}

/// Reload on any of `events` broadcast on `channel`.
pub fn on(channel: Channel, events: List(String)) -> Listener {
  Listener(channel:, events:)
}

fn kind(channel: Channel) -> String {
  case channel.private {
    True -> "private"
    False -> "public"
  }
}

/// How the client names a channel, `"private:orders.42"`.
fn key(channel: Channel) -> String {
  kind(channel) <> ":" <> channel.name
}

fn topic(channel: Channel) -> String {
  "howdy_inertia:" <> key(channel)
}

/// The listeners as the page object lists them.
@internal
pub fn listeners_json(listeners: List(Listener)) -> Json {
  json.array(listeners, fn(listener) {
    json.object([
      #(
        "channel",
        json.object([
          #("name", json.string(listener.channel.name)),
          #("type", json.string(kind(listener.channel))),
        ]),
      ),
      #("events", json.array(listener.events, json.string)),
    ])
  })
}

// -- Broadcasting ------------------------------------------------------------

/// Tell every page listening on `channel` that `event` happened. Live props
/// listening for it take their new values from `props`, and those not in
/// `props` are reloaded. Returns at once; slow browsers never hold it up.
pub fn broadcast(
  channel: Channel,
  event: String,
  props: List(#(String, Json)),
) -> Nil {
  send(channel, event, props, None)
}

/// Like `broadcast`, but the page that made the request `ctx` answers, which
/// already shows the change, is left out.
pub fn broadcast_to_others(
  ctx: GuardedContext(guarded),
  channel: Channel,
  event: String,
  props: List(#(String, Json)),
) -> Nil {
  let socket_id =
    request.get_header(ctx.request, "x-socket-id") |> option.from_result
  send(channel, event, props, socket_id)
}

fn send(
  channel: Channel,
  event: String,
  props: List(#(String, Json)),
  socket_id: Option(String),
) -> Nil {
  let envelope =
    json.object(
      [
        [#("event", json.string(event))],
        case props {
          [] -> []
          props -> [#("props", json.object(props))]
        },
        case socket_id {
          Some(id) -> [#("socketId", json.string(id))]
          None -> []
        },
      ]
      |> list.flatten,
    )
  topics.broadcast_json(
    topic(channel),
    json.object([
      #("type", json.string("event")),
      #("channel", json.string(key(channel))),
      #("payload", json.object([#("__inertia", envelope)])),
    ]),
  )
}

// -- The socket --------------------------------------------------------------

type Command {
  Subscribe(Channel)
  Unsubscribe(Channel)
  Unknown
}

fn command_decoder() -> decode.Decoder(Command) {
  let channel = {
    use name <- decode.field("name", decode.string)
    use kind <- decode.field("type", decode.string)
    decode.success(#(name, kind))
  }
  use action <- decode.field("type", decode.string)
  use #(name, kind) <- decode.field("channel", channel)
  let channel = case kind {
    "public" -> Ok(Channel(name:, private: False))
    "private" -> Ok(Channel(name:, private: True))
    // Presence and encrypted channels are not supported.
    _ -> Error(Nil)
  }
  decode.success(case action, channel {
    "subscribe", Ok(channel) -> Subscribe(channel)
    "unsubscribe", Ok(channel) -> Unsubscribe(channel)
    _, _ -> Unknown
  })
}

/// The WebSocket the browser's live transport connects to. Mount it on a
/// route, behind whatever guard signs people in, and decide there who may
/// listen on each private channel:
///
/// ```gleam
/// controller.get("/inertia/live", fn(ctx) {
///   live.socket(ctx, authorize: fn(channel) {
///     case live.name(channel) {
///       "orders." <> id -> user_can_see_order(ctx.guard, id)
///       _ -> False
///     }
///   })
/// })
/// ```
///
/// `authorize` runs each time the page asks to listen on a private
/// channel, with the request that opened the socket, so it sees the
/// cookies and guard of that request. Public channels need no permission.
/// Only pages from the app's own origin may connect.
pub fn socket(
  ctx: GuardedContext(guarded),
  authorize authorize: fn(Channel) -> Bool,
) -> Response(Content) {
  websocket.new(fn(socket) {
    let id = random_id()
    let _ =
      websocket.send_json(
        socket,
        json.object([
          #("type", json.string("connected")),
          #("socketId", json.string(id)),
        ]),
      )
    id
  })
  |> websocket.on_json(command_decoder(), fn(socket, id, command) {
    case command {
      Subscribe(channel) ->
        case !channel.private || authorize(channel) {
          True -> topics.join(socket, topic(channel))
          False ->
            websocket.send_json(
              socket,
              json.object([
                #("type", json.string("rejected")),
                #("channel", json.string(key(channel))),
              ]),
            )
            |> result.unwrap(Nil)
        }
      Unsubscribe(channel) -> topics.leave(socket, topic(channel))
      Unknown -> Nil
    }
    websocket.continue(id)
  })
  |> websocket.upgrade(ctx)
}

@external(erlang, "howdy_inertia_ffi", "random_id")
fn random_id() -> String
