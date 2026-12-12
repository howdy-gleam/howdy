//// Schemas describe a JSON value once and give you everything built from
//// that description: the decoder a handler reads it with, the encoder a
//// response writes it with, and the JSON Schema the OpenAPI document shows.
//// Because all three come from one definition, the document cannot drift
//// from what the server really accepts and sends.
////
//// ```gleam
//// import howdy/openapi/schema.{type Schema}
////
//// pub fn user() -> Schema(User) {
////   {
////     use id <- schema.field("id", schema.int(), fn(user: User) { user.id })
////     use name <- schema.field(
////       "name",
////       schema.string() |> schema.max_length(50),
////       fn(user: User) { user.name },
////     )
////     schema.success(User(id:, name:))
////   }
////   |> schema.named("User")
//// }
//// ```
////
//// Objects are built like `gleam/dynamic/decode` decoders, with one extra
//// argument per field: a function reading the field back out of the value,
//// which is what lets the same schema encode.
////
//// To document an object, the fields after each one are found by calling
//// the rest of the chain with a placeholder value, such as `""` or `0`. So
//// keep the chain to `field` calls and a final `success`: code that
//// branches on a field's value only has its placeholder branch documented.
////
//// Constraints such as `max_length` are checked while decoding, and shown
//// in the document as the matching JSON Schema keyword. `rule` runs any
//// `howdy/validate` rule too, but the document cannot show what it checks.
////
//// These are `howdy/schema` from howdy itself, under the names they have
//// always had here. A schema built with either module works with both.

import gleam/dict.{type Dict}
import gleam/dynamic/decode.{type Decoder}
import gleam/json.{type Json}
import gleam/option.{type Option}
import howdy/problem.{type Problem}
import howdy/schema as core
import howdy/validate

/// A JSON value's description, decoder and encoder, for values of type `a`.
pub type Schema(a) =
  core.Schema(a)

/// The JSON Schema of a schema, without its types.
pub type Node =
  core.Node

/// One of the shapes a `one_of` value can take.
pub type Variant(a) =
  core.Variant(a)

/// Named schemas seen while rendering.
pub type Components =
  core.Components

pub fn string() -> Schema(String) {
  core.string()
}

pub fn int() -> Schema(Int) {
  core.int()
}

/// A JSON number. Integers such as `5` are accepted too.
pub fn float() -> Schema(Float) {
  core.float()
}

/// `true` or `false`. As a parameter, only the text `true` or `false`.
pub fn bool() -> Schema(Bool) {
  core.bool()
}

/// A JSON array. As a query parameter, every occurrence of the key, as in
/// `?tag=a&tag=b`.
pub fn list(of inner: Schema(a)) -> Schema(List(a)) {
  core.list(of: inner)
}

/// A JSON object used as a map from string keys to values of one schema.
pub fn dict(of inner: Schema(a)) -> Schema(Dict(String, a)) {
  core.dict(of: inner)
}

/// A value that may be `null`. For a field that may be left out, use
/// `optional_field` instead.
pub fn nullable(inner: Schema(a)) -> Schema(Option(a)) {
  core.nullable(inner)
}

/// A string that is the name of one of `variants`, as `name` gives it.
/// Decoding accepts only the listed variants; encoding names any value with
/// `name`, so write it as a `case` over the type and the compiler sees that
/// every variant has a name. Panics if `variants` is empty.
///
/// ```gleam
/// schema.enum([Admin, Member], fn(role) {
///   case role {
///     Admin -> "admin"
///     Member -> "member"
///   }
/// })
/// ```
pub fn enum(variants: List(a), name: fn(a) -> String) -> Schema(a) {
  case variants {
    [] -> panic as "howdy/openapi/schema: enum needs at least one variant"
    _ -> core.enum(variants, name)
  }
}

/// One of several shapes, each described by its own schema and turned into
/// a variant of one type with `variant`. Decoding tries the variants in
/// order and takes the first that matches, so put the most specific first.
/// Encoding is `encode`, which picks the variant's schema for a value:
/// write it as a `case` over the type, with `schema.to_json`, and the
/// compiler sees that every variant is covered. Shown as `anyOf` over the
/// variants' schemas. Panics if `variants` is empty.
///
/// ```gleam
/// schema.one_of(
///   [
///     schema.variant(circle(), fn(c) { Circle(c) }),
///     schema.variant(square(), fn(s) { Square(s) }),
///   ],
///   encode: fn(shape) {
///     case shape {
///       Circle(c) -> schema.to_json(c, circle())
///       Square(s) -> schema.to_json(s, square())
///     }
///   },
/// )
/// ```
pub fn one_of(
  variants: List(Variant(a)),
  encode encode: fn(a) -> Json,
) -> Schema(a) {
  case variants {
    [] -> panic as "howdy/openapi/schema: one_of needs at least one variant"
    _ -> core.one_of(variants, encode:)
  }
}

pub fn variant(inner: Schema(b), to to: fn(b) -> a) -> Variant(a) {
  core.variant(inner, to: to)
}

/// A required object field. `get` reads the field from the finished value,
/// for encoding. See the module docs for how chains are built.
pub fn field(
  name: String,
  schema: Schema(a),
  get: fn(r) -> a,
  next: fn(a) -> Schema(r),
) -> Schema(r) {
  core.field(name, schema, get, next)
}

/// An object field that may be missing or `null`, both of which decode to
/// `None`. `None` is left out when encoding.
pub fn optional_field(
  name: String,
  schema: Schema(a),
  get: fn(r) -> Option(a),
  next: fn(Option(a)) -> Schema(r),
) -> Schema(r) {
  core.optional_field(name, schema, get, next)
}

/// Finish an object with the value built from its fields.
pub fn success(value: r) -> Schema(r) {
  core.success(value)
}

/// Change the type a schema decodes to and encodes from. Both directions
/// must always succeed; see `try_map` for conversions that can fail.
///
/// ```gleam
/// pub fn user_id() -> Schema(UserId) {
///   schema.int() |> schema.map(to: UserId, from: fn(id) { id.value })
/// }
/// ```
pub fn map(
  schema: Schema(a),
  to to: fn(a) -> b,
  from from: fn(b) -> a,
) -> Schema(b) {
  core.map(schema, to: to, from: from)
}

/// Like `map`, but decoding can fail with a message such as
/// `"must be a date"`. `placeholder` stands in for the value when the
/// document is built and when decoding fails.
pub fn try_map(
  schema: Schema(a),
  to to: fn(a) -> Result(b, String),
  from from: fn(b) -> a,
  placeholder placeholder: b,
) -> Schema(b) {
  core.try_map(schema, to: to, from: from, placeholder: placeholder)
}

pub fn min_length(schema: Schema(String), length: Int) -> Schema(String) {
  core.min_length(schema, length)
}

pub fn max_length(schema: Schema(String), length: Int) -> Schema(String) {
  core.max_length(schema, length)
}

/// At least one character. Shown as `minLength: 1`, with the message
/// `"must not be empty"`.
pub fn not_empty(schema: Schema(String)) -> Schema(String) {
  core.not_empty(schema)
}

/// The light email check from `howdy/validate`, shown as `format: email`.
pub fn email(schema: Schema(String)) -> Schema(String) {
  core.email(schema)
}

pub fn minimum(schema: Schema(Int), value: Int) -> Schema(Int) {
  core.minimum(schema, value)
}

pub fn maximum(schema: Schema(Int), value: Int) -> Schema(Int) {
  core.maximum(schema, value)
}

/// `minimum` for a `float`, with the message `"must be at least 0.5"`.
pub fn float_minimum(schema: Schema(Float), value: Float) -> Schema(Float) {
  core.float_minimum(schema, value)
}

/// `maximum` for a `float`, with the message `"must be at most 9.5"`.
pub fn float_maximum(schema: Schema(Float), value: Float) -> Schema(Float) {
  core.float_maximum(schema, value)
}

/// At least `count` items, shown as `minItems`, with the message
/// `"must have at least 1 item"`.
pub fn min_items(schema: Schema(List(a)), count: Int) -> Schema(List(a)) {
  core.min_items(schema, count)
}

/// At most `count` items, shown as `maxItems`, with the message
/// `"must have at most 10 items"`.
pub fn max_items(schema: Schema(List(a)), count: Int) -> Schema(List(a)) {
  core.max_items(schema, count)
}

/// Run a `howdy/validate` rule while decoding. Rules may change the value,
/// as `validate.trim()` does, and a failing rule reports its problem for
/// the field. The document does not show what a rule checks; add a
/// `description` if clients need to know.
pub fn rule(schema: Schema(a), rule: validate.Rule(a)) -> Schema(a) {
  core.rule(schema, rule)
}

/// The problem a decode error from a schema describes. A rule's problem is
/// read back as it was; the decoders' type names become the matching
/// problem; any other text, such as a `try_map` message, is a `Custom`
/// problem with the code `invalid`.
pub fn problem(error: decode.DecodeError) -> Problem {
  core.problem(error)
}

/// The English message for a decode error from a schema.
pub fn message(error: decode.DecodeError) -> String {
  core.message(error)
}

/// Show the schema once, under `components/schemas/<name>`, and refer to it
/// by name everywhere it is used. Two different schemas with the same name
/// make building the document panic.
pub fn named(schema: Schema(a), name: String) -> Schema(a) {
  core.named(schema, name)
}

pub fn description(schema: Schema(a), text: String) -> Schema(a) {
  core.description(schema, text)
}

/// An example value, encoded with the schema itself.
pub fn example(schema: Schema(a), value: a) -> Schema(a) {
  core.example(schema, value)
}

/// A format hint such as `"date-time"` or `"uuid"`. Only documents the
/// value; pair it with `try_map` or `rule` to check it.
pub fn format(schema: Schema(a), name: String) -> Schema(a) {
  core.format(schema, name)
}

pub fn deprecated(schema: Schema(a)) -> Schema(a) {
  core.deprecated(schema)
}

/// Encode a value, for a response body. Pass it to `service.respond` as
/// `schema.to_json(_, user())`.
pub fn to_json(value: a, schema: Schema(a)) -> Json {
  core.to_json(value, schema)
}

/// The decoder for a schema, for reading JSON outside a handler.
pub fn decoder(schema: Schema(a)) -> Decoder(a) {
  core.decoder(schema)
}
