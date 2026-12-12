import gleam/dict
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import gleam/result
import gleam/string

/// Encode a value read back from JSON, with object keys in order.
pub fn from_dynamic(value: Dynamic) -> Json {
  let decoder =
    decode.one_of(decode.string |> decode.map(json.string), [
      decode.bool |> decode.map(json.bool),
      decode.int |> decode.map(json.int),
      decode.float |> decode.map(json.float),
      decode.list(decode.dynamic)
        |> decode.map(json.array(_, from_dynamic)),
      decode.dict(decode.string, decode.dynamic)
        |> decode.map(fn(fields) {
          dict.to_list(fields)
          |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
          |> list.map(fn(field) { #(field.0, from_dynamic(field.1)) })
          |> json.object
        }),
    ])
  decode.run(value, decoder) |> result.unwrap(json.null())
}
