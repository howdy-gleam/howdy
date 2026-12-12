import gleam/dict
import gleam/option.{type Option}
import gleam/string
import howdy/schema.{type Schema}
import howdy/schema/typescript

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
    use name <- schema.field("name", schema.string(), fn(user: User) {
      user.name
    })
    use role <- schema.field("role", role(), fn(user: User) { user.role })
    use nickname <- schema.optional_field(
      "nickname",
      schema.string() |> schema.description("What friends call them"),
      fn(user: User) { user.nickname },
    )
    schema.success(User(id:, name:, role:, nickname:))
  }
  |> schema.named("User")
}

fn type_of(schema: Schema(a)) -> String {
  let assert Ok(#(text, _)) =
    typescript.type_of(typescript.new(), schema.node(schema))
  text
}

fn declared(name: String, schema: Schema(a)) -> String {
  let assert Ok(declarations) =
    typescript.declare(typescript.new(), name, schema.node(schema))
  typescript.to_string(declarations)
}

pub fn primitives_test() {
  assert type_of(schema.string()) == "string"
  assert type_of(schema.int()) == "number"
  assert type_of(schema.float()) == "number"
  assert type_of(schema.bool()) == "boolean"
  assert type_of(role()) == "\"admin\" | \"member\""
  assert type_of(schema.enum([Nil], fn(_) { "only" })) == "\"only\""
}

pub fn collections_test() {
  assert type_of(schema.list(schema.int())) == "number[]"
  assert type_of(schema.list(role())) == "(\"admin\" | \"member\")[]"
  assert type_of(schema.nullable(schema.string())) == "string | null"
  assert type_of(schema.list(schema.nullable(schema.int())))
    == "(number | null)[]"
  assert type_of(schema.dict(schema.bool())) == "Record<string, boolean>"
  assert type_of(schema.list(schema.list(schema.string()))) == "string[][]"
}

pub fn constraints_and_mapping_keep_the_type_test() {
  let name = schema.string() |> schema.min_length(1) |> schema.max_length(9)
  assert type_of(name) == "string"
  let id = schema.int() |> schema.map(to: fn(n) { #(n) }, from: fn(id) { id.0 })
  assert type_of(id) == "number"
}

pub fn objects_and_named_schemas_test() {
  assert declared("User", user()) == "export type User = {
  id: number
  name: string
  role: \"admin\" | \"member\"
  /** What friends call them */
  nickname?: string
}
"
}

pub fn named_schemas_are_declared_once_before_their_users_test() {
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
  let assert Ok(declarations) =
    typescript.declare(typescript.new(), "Team", schema.node(team))
  assert typescript.names(declarations) == ["User", "Team"]
  let text = typescript.to_string(declarations)
  assert text == "export type User = {
  id: number
  name: string
  role: \"admin\" | \"member\"
  /** What friends call them */
  nickname?: string
}

export type Team = {
  lead: User
  members: User[]
}
"
}

pub fn type_of_collects_named_schemas_test() {
  let assert Ok(#(text, declarations)) =
    typescript.type_of(typescript.new(), schema.node(schema.list(user())))
  assert text == "User[]"
  assert typescript.names(declarations) == ["User"]
}

pub fn declaring_a_named_schema_under_its_name_test() {
  // Once, not as `type User = User`.
  let assert Ok(declarations) =
    typescript.declare(typescript.new(), "User", schema.node(user()))
  assert typescript.names(declarations) == ["User"]
  // Under another name it refers to it.
  let assert Ok(declarations) =
    typescript.declare(declarations, "Author", schema.node(user()))
  assert typescript.names(declarations) == ["User", "Author"]
  assert typescript.to_string(declarations)
    |> string.ends_with("export type Author = User\n")
}

pub fn nested_objects_are_indented_test() {
  let point = {
    use x <- schema.field("x", schema.int(), fn(p: #(Int, Int)) { p.0 })
    use y <- schema.field("y", schema.int(), fn(p: #(Int, Int)) { p.1 })
    schema.success(#(x, y))
  }
  let shape = {
    use corners <- schema.field("corners", schema.list(point), fn(s) { s })
    schema.success(corners)
  }
  assert declared("Shape", shape) == "export type Shape = {
  corners: {
    x: number
    y: number
  }[]
}
"
}

pub type Shape {
  Circle(radius: Float)
  Square(side: Float)
}

pub fn one_of_is_a_union_test() {
  let circle = {
    use radius <- schema.field("radius", schema.float(), fn(r) { r })
    schema.success(radius)
  }
  let square = {
    use side <- schema.field("side", schema.float(), fn(s) { s })
    schema.success(side)
  }
  let shape =
    schema.one_of(
      [
        schema.variant(circle |> schema.named("Circle"), Circle),
        schema.variant(square |> schema.named("Square"), Square),
      ],
      encode: fn(shape) {
        case shape {
          Circle(r) -> schema.to_json(r, circle)
          Square(s) -> schema.to_json(s, square)
        }
      },
    )
  assert type_of(schema.list(shape)) == "(Circle | Square)[]"
}

pub fn docs_test() {
  let old =
    schema.string()
    |> schema.description("The old name.\nUse name instead.")
    |> schema.deprecated
  let thing = {
    use old <- schema.field("old_name", old, fn(s) { s })
    // A description given after naming sits on the property.
    use author <- schema.field(
      "author",
      user() |> schema.description("Who wrote it"),
      fn(_) { User(1, "", Admin, option.None) },
    )
    let _ = author
    schema.success(old)
  }
  let text = declared("Thing", thing |> schema.description("A thing"))
  assert string.ends_with(
    text,
    "/** A thing */
export type Thing = {
  /**
   * The old name.
   * Use name instead.
   * @deprecated
   */
  old_name: string
  /** Who wrote it */
  author: User
}
",
  )
    as text
}

pub fn names_and_keys_that_are_not_identifiers_test() {
  let headers = {
    use agent <- schema.field("user-agent", schema.string(), fn(s) { s })
    use n <- schema.optional_field("2fa", schema.bool(), fn(_) { option.None })
    let _ = n
    schema.success(agent)
  }
  assert declared("http.Headers v2", headers)
    == "export type http_Headers_v2 = {
  \"user-agent\": string
  \"2fa\"?: boolean
}
"
  assert declared("2023", schema.int()) == "export type _2023 = number\n"
}

pub fn clashing_names_test() {
  let assert Ok(declarations) =
    typescript.declare(typescript.new(), "Thing", schema.node(schema.int()))
  assert typescript.declare(declarations, "Thing", schema.node(schema.string()))
    == Error(schema.NameClash(name: "Thing"))
  // The same type again is fine.
  let assert Ok(_) =
    typescript.declare(declarations, "Thing", schema.node(schema.int()))
  // A declaration may not take a named schema's name.
  let assert Ok(declarations) =
    typescript.declare(typescript.new(), "User", schema.node(schema.int()))
  assert typescript.type_of(declarations, schema.node(user()))
    == Error(schema.NameClash(name: "User"))
}

pub fn an_empty_object_test() {
  assert type_of(
      schema.dict(schema.int())
      |> schema.map(dict.size, fn(_) { dict.new() }),
    )
    == "Record<string, number>"
}

pub fn declare_object_test() {
  let assert Ok(declarations) =
    typescript.declare_object(typescript.new(), "UserPage", [
      typescript.field("user", schema.node(user())),
      typescript.optional_field(
        "friends",
        schema.node(schema.list(user()) |> schema.description("Loaded later")),
      ),
    ])
  assert typescript.names(declarations) == ["User", "UserPage"]
  assert string.ends_with(
    typescript.to_string(declarations),
    "export type UserPage = {
  user: User
  /** Loaded later */
  friends?: User[]
}
",
  )
  let assert Ok(declarations) =
    typescript.declare_object(typescript.new(), "Empty", [])
  assert typescript.to_string(declarations)
    == "export type Empty = Record<string, never>\n"
}
