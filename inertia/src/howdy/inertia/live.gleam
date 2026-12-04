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
////
//// A presence channel also knows who is listening. Serve the socket with
//// `socket_as`, saying who the visitor is, and list them in a prop that
//// reloads as people come and go:
////
//// ```gleam
//// let viewers = live.presence("orders." <> id)
////
//// inertia.page("Orders/Show")
//// |> inertia.computed("viewers", fn() { json.preprocessed_array(live.members(viewers)) })
//// |> inertia.live("viewers", on: [live.on(viewers, [live.joined, live.left])])
//// ```

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/erlang/process.{type Pid}
import gleam/http/request
import gleam/http/response.{type Response}
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import howdy/content.{type Content}
import howdy/controller.{type GuardedContext}
import howdy/inertia/internal/value
import howdy/websocket.{type Socket}
import howdy/websocket/channel as topics
import howdy/websocket/presence.{type Presence}

/// A channel the browser listens on. Anyone may listen on a public one;
/// a private or presence one only when the socket's `authorize` agrees.
pub opaque type Channel {
  Channel(name: String, kind: Kind)
}

type Kind {
  Public
  Private
  PresenceChannel
}

/// A channel anyone may listen on, such as `"stats"`.
pub fn public(name: String) -> Channel {
  Channel(name:, kind: Public)
}

/// A channel only those `authorize` allows may listen on, such as
/// `"orders.42"` for the people who can see order 42.
pub fn private(name: String) -> Channel {
  Channel(name:, kind: Private)
}

/// A private channel that also knows who is listening: `members` lists
/// them, and the channel's listeners hear `joined` and `left` as they come
/// and go. Only a socket served with `socket_as` may listen, as it says who
/// the visitor is.
pub fn presence(name: String) -> Channel {
  Channel(name:, kind: PresenceChannel)
}

/// The channel's name, as given to `public`, `private` or `presence`.
pub fn name(channel: Channel) -> String {
  channel.name
}

/// Whether listening needs `authorize` to agree: true for private and
/// presence channels.
pub fn is_private(channel: Channel) -> Bool {
  channel.kind != Public
}

/// Whether it is a presence channel.
pub fn is_presence(channel: Channel) -> Bool {
  channel.kind == PresenceChannel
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
  case channel.kind {
    Public -> "public"
    Private -> "private"
    PresenceChannel -> "presence"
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

// -- Presence ----------------------------------------------------------------

/// Who a visitor is on presence channels: an `id` that is the same for each
/// of their tabs and devices, usually their user id, and `info` to show
/// others, such as their name. Build with `member`.
pub opaque type Member {
  Member(id: String, info: Json)
}

/// The visitor with this `id`, shown to others as `info`.
pub fn member(id id: String, info info: Json) -> Member {
  Member(id:, info:)
}

/// The event a presence channel's listeners hear when someone starts
/// listening.
pub const joined = "MemberJoined"

/// The event a presence channel's listeners hear when someone stops
/// listening, by leaving the page, closing it or losing their connection.
pub const left = "MemberLeft"

fn members_presence() -> Presence(Json) {
  presence.new(
    "howdy_inertia",
    encode: fn(info) { info },
    decoder: decode.dynamic |> decode.map(value.from_dynamic),
  )
}

/// The `info` of everyone listening on a presence channel, across every
/// node, once each however many tabs they have open, ordered by id. Empty
/// for other channels.
pub fn members(channel: Channel) -> List(Json) {
  case channel.kind {
    PresenceChannel ->
      presence.list(members_presence(), channel.name)
      |> list.filter_map(fn(entry) { list.first(entry.metas) })
    Public | Private -> []
  }
}

// -- The socket --------------------------------------------------------------

type Command {
  Subscribe(Channel)
  Unsubscribe(Channel)
  /// A subscribe to a kind of channel the socket does not serve, such as
  /// `encrypted-private`, named as the client names it.
  Unsupported(key: String)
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
    "public" -> Ok(Channel(name:, kind: Public))
    "private" -> Ok(Channel(name:, kind: Private))
    "presence" -> Ok(Channel(name:, kind: PresenceChannel))
    // Encrypted channels hide events from a relay between the app and the
    // browser. Here the app is the socket server, so there is none, and
    // TLS already protects events on the way: use a private channel.
    _ -> Error(Nil)
  }
  decode.success(case action, channel {
    "subscribe", Ok(channel) -> Subscribe(channel)
    "subscribe", Error(Nil) -> Unsupported(kind <> ":" <> name)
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
/// Only pages from the app's own origin may connect. Presence channels are
/// refused; serve them with `socket_as`.
pub fn socket(
  ctx: GuardedContext(guarded),
  authorize authorize: fn(Channel) -> Bool,
) -> Response(Content) {
  serve(ctx, None, authorize)
}

/// `socket` for a visitor known as `member` on presence channels, which
/// they may listen on when `authorize` agrees, as for private ones:
///
/// ```gleam
/// controller.get("/inertia/live", fn(ctx) {
///   let user = ctx.guard
///   let member = live.member(id: user.id, info: json.object([#("name", json.string(user.name))]))
///   live.socket_as(ctx, member, authorize: fn(channel) { can_see(user, channel) })
/// })
/// ```
pub fn socket_as(
  ctx: GuardedContext(guarded),
  member: Member,
  authorize authorize: fn(Channel) -> Bool,
) -> Response(Content) {
  serve(ctx, Some(member), authorize)
}

type State {
  State(id: String, watchers: Dict(String, Pid))
}

/// What a presence channel's watcher tells the socket.
type Changed {
  Changed(channel: Channel, event: String, members: List(Json))
}

fn serve(
  ctx: GuardedContext(guarded),
  member: Option(Member),
  authorize: fn(Channel) -> Bool,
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
    State(id:, watchers: dict.new())
  })
  |> websocket.on_json(command_decoder(), fn(socket, state, command) {
    websocket.continue(case command {
      Subscribe(channel) -> subscribe(socket, state, channel, member, authorize)
      Unsubscribe(channel) -> unsubscribe(socket, state, channel, member)
      Unsupported(key) -> {
        reject(socket, key)
        state
      }
      Unknown -> state
    })
  })
  |> websocket.on_message(fn(socket, state, changed: Changed) {
    // A watcher's last words can arrive after the channel was left.
    case dict.has_key(state.watchers, changed.channel.name) {
      True -> {
        let payload =
          json.object([
            #(
              "__inertia",
              json.object([#("event", json.string(changed.event))]),
            ),
            #("members", json.preprocessed_array(changed.members)),
          ])
        let _ =
          websocket.send_json(
            socket,
            json.object([
              #("type", json.string("event")),
              #("channel", json.string(key(changed.channel))),
              #("payload", payload),
            ]),
          )
        Nil
      }
      False -> Nil
    }
    websocket.continue(state)
  })
  |> websocket.upgrade(ctx)
}

fn subscribe(
  socket: Socket(Changed),
  state: State,
  channel: Channel,
  member: Option(Member),
  authorize: fn(Channel) -> Bool,
) -> State {
  let allowed = case channel.kind, member {
    Public, _ -> True
    Private, _ -> authorize(channel)
    PresenceChannel, Some(_) -> authorize(channel)
    PresenceChannel, None -> False
  }
  case allowed, channel.kind, member {
    False, _, _ -> {
      reject(socket, key(channel))
      state
    }
    True, PresenceChannel, Some(member) ->
      case dict.has_key(state.watchers, channel.name) {
        True -> state
        False -> {
          topics.join(socket, topic(channel))
          // Watch before joining, so this page hears of itself and
          // reloads the members it was rendered without.
          let watcher = watch(socket, channel)
          presence.track(
            members_presence(),
            websocket.pid(socket),
            channel.name,
            key: member.id,
            meta: member.info,
          )
          State(
            ..state,
            watchers: dict.insert(state.watchers, channel.name, watcher),
          )
        }
      }
    True, _, _ -> {
      topics.join(socket, topic(channel))
      state
    }
  }
}

/// Tell the client it may not listen on a channel, which Inertia warns of
/// in the browser's console.
fn reject(socket: Socket(Changed), key: String) -> Nil {
  let _ =
    websocket.send_json(
      socket,
      json.object([
        #("type", json.string("rejected")),
        #("channel", json.string(key)),
      ]),
    )
  Nil
}

fn unsubscribe(
  socket: Socket(Changed),
  state: State,
  channel: Channel,
  member: Option(Member),
) -> State {
  topics.leave(socket, topic(channel))
  case channel.kind, member, dict.get(state.watchers, channel.name) {
    PresenceChannel, Some(member), Ok(watcher) -> {
      process.kill(watcher)
      presence.untrack(
        members_presence(),
        websocket.pid(socket),
        channel.name,
        key: member.id,
      )
      State(..state, watchers: dict.delete(state.watchers, channel.name))
    }
    _, _, _ -> state
  }
}

/// Start a process that tells the socket when someone joins or leaves a
/// presence channel, until the socket exits or kills it. Returns once it
/// is watching.
fn watch(socket: Socket(Changed), channel: Channel) -> Pid {
  let subject = websocket.subject(socket)
  let owner = websocket.pid(socket)
  let ready = process.new_subject()
  let pid =
    process.spawn_unlinked(fn() {
      let monitor = process.monitor(owner)
      let diffs = process.new_subject()
      let present =
        presence.subscribe(members_presence(), channel.name, diffs, fn(diff) {
          diff
        })
        |> list.map(fn(entry) { #(entry.key, list.length(entry.metas)) })
        |> dict.from_list
      process.send(ready, Nil)
      let selector =
        process.new_selector()
        |> process.select_map(diffs, Ok)
        |> process.select_specific_monitor(monitor, Error)
      watch_loop(selector, subject, channel, present)
    })
  let assert Ok(Nil) = process.receive(ready, 5000)
    as "howdy/inertia/live: the presence tracker did not answer"
  pid
}

/// `present` counts each member's connections, so a second tab of someone
/// already there is no news, and neither is closing it.
fn watch_loop(
  selector: process.Selector(Result(presence.Diff(Json), process.Down)),
  subject: process.Subject(Changed),
  channel: Channel,
  present: Dict(String, Int),
) -> Nil {
  case process.selector_receive_forever(selector) {
    Ok(diff) -> {
      let before = present
      let present =
        list.fold(diff.joins, present, fn(present, entry) {
          dict.upsert(present, entry.key, fn(count) {
            option.unwrap(count, 0) + list.length(entry.metas)
          })
        })
      let present =
        list.fold(diff.leaves, present, fn(present, entry) {
          let count =
            result.unwrap(dict.get(present, entry.key), 0)
            - list.length(entry.metas)
          case count > 0 {
            True -> dict.insert(present, entry.key, count)
            False -> dict.delete(present, entry.key)
          }
        })
      let arrived =
        list.filter(diff.joins, fn(entry) {
          !dict.has_key(before, entry.key) && dict.has_key(present, entry.key)
        })
      let gone =
        list.filter(diff.leaves, fn(entry) {
          dict.has_key(before, entry.key) && !dict.has_key(present, entry.key)
        })
      let infos = fn(entries: List(presence.Entry(Json))) {
        list.filter_map(entries, fn(entry) { list.first(entry.metas) })
      }
      case arrived {
        [] -> Nil
        _ -> process.send(subject, Changed(channel, joined, infos(arrived)))
      }
      case gone {
        [] -> Nil
        _ -> process.send(subject, Changed(channel, left, infos(gone)))
      }
      watch_loop(selector, subject, channel, present)
    }
    Error(_) -> Nil
  }
}

@external(erlang, "howdy_inertia_ffi", "random_id")
fn random_id() -> String
