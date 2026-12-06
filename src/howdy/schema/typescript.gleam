//// TypeScript types for the JSON that schemas describe, so a frontend can
//// type what the server sends from the same definition that encodes it.
////
//// ```gleam
//// import howdy/schema
//// import howdy/schema/typescript
////
//// let assert Ok(types) =
////   typescript.new()
////   |> typescript.declare("User", schema.node(user()))
//// typescript.to_string(types)
//// ```
////
//// gives
////
//// ```ts
//// export type User = {
////   id: number
////   name: string
////   role: "admin" | "member"
////   nickname?: string
//// }
//// ```
////
//// A schema given a name with `schema.named` becomes a type of that name,
//// declared once and referred to wherever it is used. Integers and floats
//// are both `number`, a `nullable` value is `T | null`, an `enum` is a
//// union of its names, a `dict` is `Record<string, T>` and `one_of` is a
//// union of its variants. An `optional_field` is optional, `name?: T`, as
//// a missing value is left out when encoding. Descriptions and
//// `deprecated` become doc comments, which editors show on hover.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import howdy/schema.{type NameClash, type Node, NameClash}

/// TypeScript type declarations, collected as types are printed: the
/// named schemas met along the way, and those added with `declare`.
pub opaque type Declarations {
  Declarations(types: Dict(String, String), order: List(String))
}

/// No declarations yet.
pub fn new() -> Declarations {
  Declarations(types: dict.new(), order: [])
}

/// The TypeScript type of the values a schema describes, such as
/// `string[]` or `{ id: number }`, for use in a declaration of your own.
/// Named schemas inside it are referred to by name and added to the
/// declarations.
pub fn type_of(
  declarations: Declarations,
  node: Node,
) -> Result(#(String, Declarations), NameClash) {
  use #(printed, declarations) <- result.map(print(node, 0, declarations))
  #(printed.text, declarations)
}

/// Declare `export type <name> = ...` for a schema, along with the named
/// schemas it uses. A schema already named `name` is declared just once.
///
/// Two different types may not share a name: that is a `NameClash`, as is
/// a `name` that a different named schema already has. Characters a
/// TypeScript name cannot have become `_`.
pub fn declare(
  declarations: Declarations,
  name: String,
  node: Node,
) -> Result(Declarations, NameClash) {
  let name = identifier(name)
  use #(printed, declarations) <- result.try(print(node, 0, declarations))
  case printed.text == name {
    // The schema is the named one itself, already declared.
    True -> Ok(declarations)
    False ->
      add_entry(
        declarations,
        name,
        doc(schema.parts(node).keywords, 0) <> declaration(name, printed.text),
      )
  }
}

/// A property of an object type built with `declare_object`.
pub opaque type Field {
  Field(name: String, node: Node, optional: Bool)
}

/// A property that is always there, `name: T`.
pub fn field(name: String, node: Node) -> Field {
  Field(name:, node:, optional: False)
}

/// A property that may be missing, `name?: T`.
pub fn optional_field(name: String, node: Node) -> Field {
  Field(name:, node:, optional: True)
}

/// Declare `export type <name> = { ... }` from properties described by
/// separate schemas, such as the props of a page, along with the named
/// schemas they use.
///
/// ```gleam
/// typescript.declare_object(declarations, "UserPage", [
///   typescript.field("user", schema.node(user())),
///   typescript.optional_field("activity", schema.node(schema.list(event()))),
/// ])
/// ```
pub fn declare_object(
  declarations: Declarations,
  name: String,
  fields: List(Field),
) -> Result(Declarations, NameClash) {
  let name = identifier(name)
  let properties = list.map(fields, fn(field) { #(field.name, field.node) })
  let required =
    list.filter_map(fields, fn(field) {
      case field.optional {
        True -> Error(Nil)
        False -> Ok(field.name)
      }
    })
  use #(printed, declarations) <- result.try(case properties {
    [] -> Ok(#(Printed("Record<string, never>", False), declarations))
    _ -> print_object(properties, required, 0, declarations)
  })
  add_entry(declarations, name, declaration(name, printed.text))
}

/// Every declaration, each type after the types it uses.
pub fn to_string(declarations: Declarations) -> String {
  list.reverse(declarations.order)
  |> list.filter_map(fn(name) { dict.get(declarations.types, name) })
  |> list.map(fn(entry) { entry <> "\n" })
  |> string.join("\n")
}

/// The names declared so far, in the order `to_string` writes them.
pub fn names(declarations: Declarations) -> List(String) {
  list.reverse(declarations.order)
}

// -- Printing ----------------------------------------------------------------

/// A type, and whether it is a union, which needs parentheses inside `[]`.
type Printed {
  Printed(text: String, union: Bool)
}

fn print(
  node: Node,
  indent: Int,
  declarations: Declarations,
) -> Result(#(Printed, Declarations), NameClash) {
  let parts = schema.parts(node)
  case parts.name {
    Some(name) -> {
      let name = identifier(name)
      let body = schema.parts(parts.body)
      use #(printed, declarations) <- result.try(print(
        parts.body,
        0,
        declarations,
      ))
      let entry = doc(body.keywords, 0) <> declaration(name, printed.text)
      use declarations <- result.map(add_entry(declarations, name, entry))
      #(Printed(name, False), declarations)
    }
    None ->
      case parts.any_of {
        [] -> print_kind(parts, indent, declarations)
        members -> {
          use #(texts, declarations) <- result.map(
            list.try_fold(members, #([], declarations), fn(acc, member) {
              let #(texts, declarations) = acc
              use #(printed, declarations) <- result.map(print(
                member,
                indent,
                declarations,
              ))
              #([printed.text, ..texts], declarations)
            }),
          )
          let texts = list.reverse(texts) |> list.unique
          #(
            Printed(string.join(texts, " | "), list.length(texts) > 1),
            declarations,
          )
        }
      }
  }
}

fn print_kind(
  parts: schema.Parts,
  indent: Int,
  declarations: Declarations,
) -> Result(#(Printed, Declarations), NameClash) {
  let plain = fn(text) { Ok(#(Printed(text, False), declarations)) }
  case parts.kind {
    Some("string") ->
      case literals(parts.keywords) {
        [] -> plain("string")
        [one] -> plain(one)
        names -> Ok(#(Printed(string.join(names, " | "), True), declarations))
      }
    Some("integer") | Some("number") -> plain("number")
    Some("boolean") -> plain("boolean")
    Some("null") -> plain("null")
    Some("array") ->
      case parts.items {
        None -> plain("unknown[]")
        Some(items) -> {
          use #(item, declarations) <- result.map(print(
            items,
            indent,
            declarations,
          ))
          let text = case item.union {
            True -> "(" <> item.text <> ")[]"
            False -> item.text <> "[]"
          }
          #(Printed(text, False), declarations)
        }
      }
    Some("object") ->
      case parts.properties, parts.values {
        [], Some(values) -> {
          use #(value, declarations) <- result.map(print(
            values,
            indent,
            declarations,
          ))
          #(
            Printed("Record<string, " <> value.text <> ">", False),
            declarations,
          )
        }
        [], None -> plain("Record<string, unknown>")
        properties, _ ->
          print_object(properties, parts.required, indent, declarations)
      }
    _ -> plain("unknown")
  }
}

fn print_object(
  properties: List(#(String, Node)),
  required: List(String),
  indent: Int,
  declarations: Declarations,
) -> Result(#(Printed, Declarations), NameClash) {
  use #(lines, declarations) <- result.map(
    list.try_fold(properties, #([], declarations), fn(acc, property) {
      let #(lines, declarations) = acc
      let #(key, node) = property
      use #(printed, declarations) <- result.map(print(
        node,
        indent + 1,
        declarations,
      ))
      let parts = schema.parts(node)
      // A named property's own description sits beside its reference.
      let keywords = case parts.name {
        Some(_) -> parts.outer
        None -> parts.keywords
      }
      let optional = case list.contains(required, key) {
        True -> ""
        False -> "?"
      }
      let line =
        doc(keywords, indent + 1)
        <> pad(indent + 1)
        <> property_name(key)
        <> optional
        <> ": "
        <> printed.text
      #([line, ..lines], declarations)
    }),
  )
  #(
    Printed(
      "{\n"
        <> string.join(list.reverse(lines), "\n")
        <> "\n"
        <> pad(indent)
        <> "}",
      False,
    ),
    declarations,
  )
}

fn declaration(name: String, text: String) -> String {
  "export type " <> name <> " = " <> text
}

fn add_entry(
  declarations: Declarations,
  name: String,
  entry: String,
) -> Result(Declarations, NameClash) {
  case dict.get(declarations.types, name) {
    Ok(existing) if existing == entry -> Ok(declarations)
    Ok(_) -> Error(NameClash(name:))
    Error(Nil) ->
      Ok(
        Declarations(
          types: dict.insert(declarations.types, name, entry),
          order: [name, ..declarations.order],
        ),
      )
  }
}

// -- Pieces ------------------------------------------------------------------

/// An enum's names, as TypeScript string literals.
fn literals(keywords: List(#(String, Json))) -> List(String) {
  case list.key_find(keywords, "enum") {
    Ok(values) ->
      json.parse(json.to_string(values), decode.list(decode.string))
      |> result.unwrap([])
      |> list.map(fn(name) { json.to_string(json.string(name)) })
    Error(Nil) -> []
  }
}

/// A doc comment from `description` and `deprecated`, or nothing.
fn doc(keywords: List(#(String, Json)), indent: Int) -> String {
  let description =
    list.key_find(keywords, "description")
    |> result.try(fn(value) {
      json.parse(json.to_string(value), decode.string)
      |> result.replace_error(Nil)
    })
    |> option.from_result
  let deprecated = list.key_find(keywords, "deprecated") |> result.is_ok
  let lines =
    list.flatten([
      case description {
        Some(text) ->
          string.split(text, "\n")
          |> list.map(fn(line) { string.replace(line, "*/", "*\\/") })
        None -> []
      },
      case deprecated {
        True -> ["@deprecated"]
        False -> []
      },
    ])
  let prefix = pad(indent)
  case lines {
    [] -> ""
    [line] -> prefix <> "/** " <> line <> " */\n"
    lines ->
      prefix
      <> "/**\n"
      <> string.concat(
        list.map(lines, fn(line) { prefix <> " * " <> line <> "\n" }),
      )
      <> prefix
      <> " */\n"
  }
}

fn pad(indent: Int) -> String {
  string.repeat("  ", indent)
}

/// A property name, quoted when it is not a plain identifier.
fn property_name(key: String) -> String {
  case is_identifier(key) {
    True -> key
    False -> json.to_string(json.string(key))
  }
}

/// A type name, with characters TypeScript names cannot have as `_`.
fn identifier(name: String) -> String {
  let name =
    string.to_graphemes(name)
    |> list.map(fn(char) {
      case identifier_char(char) {
        True -> char
        False -> "_"
      }
    })
    |> string.concat
  case string.first(name) {
    Error(Nil) -> "_"
    Ok(first) ->
      case string.contains("0123456789", first) {
        True -> "_" <> name
        False -> name
      }
  }
}

fn is_identifier(name: String) -> Bool {
  case string.first(name) {
    Error(Nil) -> False
    Ok(first) ->
      !string.contains("0123456789", first)
      && list.all(string.to_graphemes(name), identifier_char)
  }
}

fn identifier_char(char: String) -> Bool {
  string.contains(
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_$",
    char,
  )
}
