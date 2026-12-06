import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import howdy/schema.{type Schema}

pub type Role {
  Admin
  Member
}

pub type User {
  User(id: Int, name: String, role: Role, nickname: Option(String))
}

fn role() -> Schema(Role) {
  schema.enum([Admin, Member], fn(role) {
    case role {
      Admin -> "admin"
      Member -> "member"
    }
  })
}

fn user() -> Schema(User) {
  {
    use id <- schema.field("id", schema.int(), fn(user: User) { user.id })
    use name <- schema.field(
      "name",
      schema.string() |> schema.not_empty |> schema.max_length(20),
      fn(user: User) { user.name },
    )
    use role <- schema.field("role", role(), fn(user: User) { user.role })
    use nickname <- schema.optional_field(
      "nickname",
      schema.string(),
      fn(user: User) { user.nickname },
    )
    schema.success(User(id:, name:, role:, nickname:))
  }
  |> schema.named("User")
}

fn rendered(node: schema.Node) -> #(String, List(#(String, String))) {
  let assert Ok(#(json, components)) =
    schema.render(node, schema.components(), references: "#/$defs/")
  #(
    json.to_string(json),
    schema.component_list(components)
      |> list.map(fn(entry) { #(entry.0, json.to_string(entry.1)) }),
  )
}

// -- Decoding and encoding ---------------------------------------------------

pub fn round_trips_test() {
  let ada = User(id: 1, name: "Ada", role: Admin, nickname: Some("ada"))
  let text = json.to_string(schema.to_json(ada, user()))
  assert text
    == "{\"id\":1,\"name\":\"Ada\",\"role\":\"admin\",\"nickname\":\"ada\"}"
  assert json.parse(text, schema.decoder(user())) == Ok(ada)

  // A missing optional field is left out, and reads back as None.
  let bo = User(id: 2, name: "Bo", role: Member, nickname: None)
  let text = json.to_string(schema.to_json(bo, user()))
  assert text == "{\"id\":2,\"name\":\"Bo\",\"role\":\"member\"}"
  assert json.parse(text, schema.decoder(user())) == Ok(bo)
}

pub fn constraints_are_checked_while_decoding_test() {
  let assert Error(json.UnableToDecode([error])) =
    json.parse(
      "{\"id\":1,\"name\":\"\",\"role\":\"admin\"}",
      schema.decoder(user()),
    )
  assert error.path == ["name"]
  assert schema.message(error) == "must not be empty"

  let assert Error(json.UnableToDecode([error])) =
    json.parse(
      "{\"id\":1,\"name\":\"Ann\",\"role\":\"boss\"}",
      schema.decoder(user()),
    )
  assert error.path == ["role"]
}

// -- Describing --------------------------------------------------------------

pub fn render_describes_a_schema_as_json_schema_test() {
  let tags =
    schema.list(schema.string() |> schema.min_length(1))
    |> schema.max_items(3)
    |> schema.description("Labels")
  assert rendered(schema.node(tags))
    == #(
      "{\"type\":\"array\",\"maxItems\":3,\"description\":\"Labels\",\"items\":{\"type\":\"string\",\"minLength\":1}}",
      [],
    )
  assert rendered(schema.node(schema.nullable(schema.int())))
    == #("{\"anyOf\":[{\"type\":\"integer\"},{\"type\":\"null\"}]}", [])
}

pub fn named_schemas_are_referred_to_test() {
  let team = {
    use lead <- schema.field("lead", user(), fn(team: #(User, List(User))) {
      team.0
    })
    use members <- schema.field(
      "members",
      schema.list(user()),
      fn(team: #(User, List(User))) { team.1 },
    )
    schema.success(#(lead, members))
  }
  let #(json, components) = rendered(schema.node(team))
  assert json
    == "{\"type\":\"object\",\"properties\":{\"lead\":{\"$ref\":\"#/$defs/User\"},\"members\":{\"type\":\"array\",\"items\":{\"$ref\":\"#/$defs/User\"}}},\"required\":[\"lead\",\"members\"]}"
  // Described once, however often it is used.
  assert components
    == [
      #(
        "User",
        "{\"type\":\"object\",\"properties\":{\"id\":{\"type\":\"integer\"},\"name\":{\"type\":\"string\",\"minLength\":1,\"maxLength\":20},\"role\":{\"type\":\"string\",\"enum\":[\"admin\",\"member\"]},\"nickname\":{\"type\":\"string\"}},\"required\":[\"id\",\"name\",\"role\"]}",
      ),
    ]
}

pub fn keywords_after_naming_sit_beside_the_reference_test() {
  let author = user() |> schema.description("Who wrote it")
  assert rendered(schema.node(author)).0
    == "{\"$ref\":\"#/$defs/User\",\"description\":\"Who wrote it\"}"
}

pub fn two_schemas_with_one_name_clash_test() {
  let pair = {
    use a <- schema.field(
      "a",
      schema.string() |> schema.named("Thing"),
      fn(pair: #(String, Int)) { pair.0 },
    )
    use b <- schema.field(
      "b",
      schema.int() |> schema.named("Thing"),
      fn(pair: #(String, Int)) { pair.1 },
    )
    schema.success(#(a, b))
  }
  assert schema.render(
      schema.node(pair),
      schema.components(),
      references: "#/$defs/",
    )
    == Error(schema.NameClash(name: "Thing"))
}

pub fn components_carry_over_between_renders_test() {
  let assert Ok(#(_, components)) =
    schema.render(
      schema.node(user()),
      schema.components(),
      references: "#/components/schemas/",
    )
  let assert Ok(#(json, components)) =
    schema.render(
      schema.node(schema.list(user())),
      components,
      references: "#/components/schemas/",
    )
  assert json.to_string(json)
    == "{\"type\":\"array\",\"items\":{\"$ref\":\"#/components/schemas/User\"}}"
  assert list.map(schema.component_list(components), fn(entry) { entry.0 })
    == ["User"]
}

pub fn is_object_test() {
  assert schema.is_object(user())
  assert !schema.is_object(schema.string())
  assert !schema.is_object(schema.list(user()))
}

pub fn placeholder_test() {
  assert schema.placeholder(schema.int()) == 0
  assert schema.placeholder(schema.string()) == ""
  assert schema.placeholder(schema.list(schema.int())) == []
  let User(..) = schema.placeholder(user())
}

// -- Reading text ------------------------------------------------------------

pub fn from_text_reads_parameters_test() {
  assert schema.from_text(schema.int(), ["42"]) == Ok(42)
  assert schema.from_text(schema.bool(), ["true"]) == Ok(True)
  assert schema.from_text(schema.string(), ["hi"]) == Ok("hi")
  // Anything but a list takes exactly one value.
  let assert Error(_) = schema.from_text(schema.int(), ["1", "2"])
  let assert Error(_) = schema.from_text(schema.int(), ["many"])

  let ids = schema.list(schema.int())
  assert schema.is_repeated(ids)
  assert !schema.is_repeated(schema.int())
  assert schema.from_text(ids, ["1", "2"]) == Ok([1, 2])
  assert schema.from_text(ids, []) == Ok([])
}

pub fn decoder_works_with_plain_decoders_test() {
  let decoder = decode.at(["user"], schema.decoder(user()))
  assert json.parse(
      "{\"user\":{\"id\":3,\"name\":\"Cy\",\"role\":\"member\"}}",
      decoder,
    )
    == Ok(User(id: 3, name: "Cy", role: Member, nickname: None))
}
