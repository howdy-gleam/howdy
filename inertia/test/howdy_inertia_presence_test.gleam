import gleam/json
import gleam/list
import gleam/string
import howdy
import howdy/controller
import howdy/inertia
import howdy/inertia/live
import howdy/testing

// Presence channels for live props: who is listening, and events as they
// come and go. Each test uses its own room, as the tracker is shared.

fn app() -> howdy.App {
  howdy.new()
  |> howdy.middleware(
    inertia.middleware(inertia.new(inertia.React, entry: "assets/app.tsx")),
  )
  |> howdy.controller(
    controller.new("/")
    |> controller.get("/rooms/:room", fn(ctx) {
      let assert Ok(room) = controller.param(ctx, "room")
      let channel = live.presence("rooms." <> room)
      inertia.page("Room")
      |> inertia.computed("viewers", fn() {
        json.preprocessed_array(live.members(channel))
      })
      |> inertia.live("viewers", on: [
        live.on(channel, [live.joined, live.left]),
      ])
      |> inertia.respond(ctx)
    })
    // As someone: /live/as/ann, shown as {"name":"ann"}.
    |> controller.get("/live/as/:who", fn(ctx) {
      let assert Ok(who) = controller.param(ctx, "who")
      let member =
        live.member(id: who, info: json.object([#("name", json.string(who))]))
      live.socket_as(ctx, member, authorize: fn(channel) {
        string.starts_with(live.name(channel), "rooms.")
      })
    })
    |> controller.get("/live", fn(ctx) {
      live.socket(ctx, authorize: fn(_) { True })
    }),
  )
}

type Socket

@external(erlang, "howdy_inertia_test_ffi", "ws_open")
fn ws_open(port: Int, path: String) -> Socket

@external(erlang, "howdy_inertia_test_ffi", "ws_send")
fn ws_send(socket: Socket, text: String) -> Nil

@external(erlang, "howdy_inertia_test_ffi", "ws_recv")
fn ws_recv(socket: Socket) -> Result(String, Nil)

@external(erlang, "howdy_inertia_test_ffi", "ws_close")
fn ws_close(socket: Socket) -> Nil

/// Run with the app listening; `open` connects a socket at a path.
fn with_server(run: fn(fn(String) -> Socket) -> a) -> a {
  let assert Ok(started) =
    app()
    |> howdy.bind(to: "127.0.0.1")
    |> howdy.listening(on: 0)
    |> howdy.start
  use <- testing.cleanup(after: fn() { howdy.stop(started.pid) })
  run(fn(path) {
    let socket = ws_open(started.data.port, path)
    let assert Ok(hello) = ws_recv(socket)
    assert string.contains(hello, "\"type\":\"connected\"")
    socket
  })
}

fn send(socket: Socket, action: String, name: String, kind: String) -> Nil {
  ws_send(
    socket,
    json.to_string(
      json.object([
        #("type", json.string(action)),
        #(
          "channel",
          json.object([
            #("name", json.string(name)),
            #("type", json.string(kind)),
          ]),
        ),
      ]),
    ),
  )
}

fn event(room: String, name: String, members: List(String)) -> String {
  "{\"type\":\"event\",\"channel\":\"presence:rooms."
  <> room
  <> "\",\"payload\":{\"__inertia\":{\"event\":\""
  <> name
  <> "\"},\"members\":["
  <> string.join(
    {
      use who <- list.map(members)
      "{\"name\":\"" <> who <> "\"}"
    },
    ",",
  )
  <> "]}}"
}

fn names(room: String) -> List(String) {
  live.members(live.presence("rooms." <> room))
  |> list.map(json.to_string)
}

fn viewers(room: String) -> String {
  testing.get("/rooms/" <> room)
  |> testing.header("x-inertia", "true")
  |> testing.send(app())
  |> testing.text
}

pub fn members_come_and_go_test() {
  use open <- with_server
  let ann = open("/live/as/ann")
  send(ann, "subscribe", "rooms.1", "presence")
  // Ann's page was rendered before she joined, so it hears of her too.
  assert ws_recv(ann) == Ok(event("1", live.joined, ["ann"]))
  assert names("1") == ["{\"name\":\"ann\"}"]

  let bob = open("/live/as/bob")
  send(bob, "subscribe", "rooms.1", "presence")
  assert ws_recv(bob) == Ok(event("1", live.joined, ["bob"]))
  assert ws_recv(ann) == Ok(event("1", live.joined, ["bob"]))
  assert names("1") == ["{\"name\":\"ann\"}", "{\"name\":\"bob\"}"]
  assert string.contains(
    viewers("1"),
    "\"viewers\":[{\"name\":\"ann\"},{\"name\":\"bob\"}]",
  )

  // Closing the page leaves.
  ws_close(bob)
  assert ws_recv(ann) == Ok(event("1", live.left, ["bob"]))
  assert names("1") == ["{\"name\":\"ann\"}"]
  ws_close(ann)
}

pub fn leaving_the_channel_test() {
  use open <- with_server
  let ann = open("/live/as/ann")
  let bob = open("/live/as/bob")
  send(ann, "subscribe", "rooms.2", "presence")
  assert ws_recv(ann) == Ok(event("2", live.joined, ["ann"]))
  send(bob, "subscribe", "rooms.2", "presence")
  assert ws_recv(bob) == Ok(event("2", live.joined, ["bob"]))
  assert ws_recv(ann) == Ok(event("2", live.joined, ["bob"]))

  // Bob's page stops listening, as when he visits another page.
  send(bob, "unsubscribe", "rooms.2", "presence")
  assert ws_recv(ann) == Ok(event("2", live.left, ["bob"]))
  assert ws_recv(bob) == Error(Nil)
  assert names("2") == ["{\"name\":\"ann\"}"]

  // And again when he comes back.
  send(bob, "subscribe", "rooms.2", "presence")
  assert ws_recv(bob) == Ok(event("2", live.joined, ["bob"]))
  assert ws_recv(ann) == Ok(event("2", live.joined, ["bob"]))
  ws_close(ann)
  ws_close(bob)
}

pub fn two_tabs_count_once_test() {
  use open <- with_server
  let first = open("/live/as/ann")
  let second = open("/live/as/ann")
  send(first, "subscribe", "rooms.3", "presence")
  assert ws_recv(first) == Ok(event("3", live.joined, ["ann"]))
  // Ann opening a second tab is no news: she was already there, and the
  // tab's page was rendered with her.
  send(second, "subscribe", "rooms.3", "presence")
  assert ws_recv(second) == Error(Nil)
  assert ws_recv(first) == Error(Nil)
  assert names("3") == ["{\"name\":\"ann\"}"]

  // Nor is closing it, but someone watching sees her leave with the last.
  let bob = open("/live/as/bob")
  send(bob, "subscribe", "rooms.3", "presence")
  assert ws_recv(bob) == Ok(event("3", live.joined, ["bob"]))
  assert ws_recv(first) == Ok(event("3", live.joined, ["bob"]))
  ws_close(second)
  assert ws_recv(bob) == Error(Nil)
  assert names("3") == ["{\"name\":\"ann\"}", "{\"name\":\"bob\"}"]
  ws_close(first)
  assert ws_recv(bob) == Ok(event("3", live.left, ["ann"]))
  ws_close(bob)
}

pub fn presence_channels_carry_app_events_test() {
  use open <- with_server
  let ann = open("/live/as/ann")
  send(ann, "subscribe", "rooms.4", "presence")
  assert ws_recv(ann) == Ok(event("4", live.joined, ["ann"]))
  live.broadcast(live.presence("rooms.4"), "Typing", [])
  assert ws_recv(ann)
    == Ok(
      "{\"type\":\"event\",\"channel\":\"presence:rooms.4\",\"payload\":{\"__inertia\":{\"event\":\"Typing\"}}}",
    )
  ws_close(ann)
}

pub fn presence_needs_authorize_and_a_member_test() {
  use open <- with_server
  let ann = open("/live/as/ann")
  send(ann, "subscribe", "lobby", "presence")
  assert ws_recv(ann)
    == Ok("{\"type\":\"rejected\",\"channel\":\"presence:lobby\"}")

  // A socket that does not say who the visitor is cannot join.
  let anonymous = open("/live")
  send(anonymous, "subscribe", "rooms.5", "presence")
  assert ws_recv(anonymous)
    == Ok("{\"type\":\"rejected\",\"channel\":\"presence:rooms.5\"}")
  assert names("5") == []
  ws_close(ann)
  ws_close(anonymous)
}

pub fn page_lists_presence_listeners_test() {
  let page = viewers("6")
  assert string.contains(
    page,
    "\"liveProps\":{\"viewers\":{\"listeners\":[{\"channel\":{\"name\":\"rooms.6\",\"type\":\"presence\"},\"events\":[\"MemberJoined\",\"MemberLeft\"]}]}}",
  )
    as page
  assert string.contains(page, "\"viewers\":[]")
}

pub fn channel_kinds_test() {
  assert live.is_private(live.presence("a"))
  assert live.is_presence(live.presence("a"))
  assert !live.is_presence(live.private("a"))
  assert live.members(live.private("a")) == []
}
