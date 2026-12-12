//// Asking the Inertia SSR server, or Vite's dev endpoint for it, to render
//// a page to HTML.

import gleam/dynamic/decode
import gleam/http
import gleam/http/request
import gleam/httpc
import gleam/int
import gleam/json
import gleam/option.{type Option}
import gleam/result
import gleam/string

/// What the server rendered: elements for the document head, and the body,
/// which already holds the page object and the hydratable root element.
pub type Rendered {
  Rendered(head: List(String), body: String)
}

/// Render `page`, the page object as JSON, by posting it to `endpoint`.
/// `Ok(None)` means the server chose not to render, as Vite's dev endpoint
/// does while it warms up; the page is then rendered in the browser.
pub fn render(
  endpoint: String,
  page: String,
  timeout: Int,
) -> Result(Option(Rendered), String) {
  use req <- result.try(
    request.to(endpoint)
    |> result.replace_error("invalid SSR URL " <> endpoint),
  )
  let req =
    req
    |> request.set_method(http.Post)
    |> request.set_header("content-type", "application/json")
    |> request.set_header("accept", "application/json")
    |> request.set_body(page)
  use res <- result.try(
    httpc.configure()
    |> httpc.timeout(timeout)
    |> httpc.dispatch(req)
    |> result.map_error(fn(error) {
      "cannot reach the SSR server at " <> endpoint <> ": " <> describe(error)
    }),
  )
  case res.status {
    200 ->
      json.parse(res.body, decode.optional(rendered_decoder()))
      |> result.replace_error(
        "the SSR server at " <> endpoint <> " answered with something else",
      )
    status ->
      Error(
        "the SSR server at "
        <> endpoint
        <> " answered "
        <> int.to_string(status)
        <> ": "
        <> error_message(res.body),
      )
  }
}

/// Whether `url` answers a `GET` with a `200`.
pub fn ping(url: String, timeout: Int) -> Result(Nil, String) {
  use req <- result.try(
    request.to(url) |> result.replace_error("invalid SSR URL " <> url),
  )
  case httpc.configure() |> httpc.timeout(timeout) |> httpc.dispatch(req) {
    Ok(res) if res.status == 200 -> Ok(Nil)
    Ok(res) -> Error(url <> " answered " <> int.to_string(res.status))
    Error(error) -> Error("cannot reach " <> url <> ": " <> describe(error))
  }
}

fn rendered_decoder() -> decode.Decoder(Rendered) {
  use head <- decode.optional_field("head", [], decode.list(decode.string))
  use body <- decode.field("body", decode.string)
  decode.success(Rendered(head:, body:))
}

/// The SSR server's error, `{"error": "...", "hint": "..."}`, or the start
/// of whatever it sent.
fn error_message(body: String) -> String {
  let decoder = {
    use error <- decode.field("error", decode.string)
    use hint <- decode.optional_field("hint", "", decode.string)
    decode.success(case hint {
      "" -> error
      hint -> error <> " (" <> hint <> ")"
    })
  }
  case json.parse(body, decoder) {
    Ok(message) -> message
    Error(_) -> string.slice(body, 0, 200)
  }
}

fn describe(error: httpc.HttpError) -> String {
  case error {
    httpc.ResponseTimeout -> "timed out"
    httpc.InvalidUtf8Response -> "the response was not UTF-8"
    httpc.FailedToConnect(..) -> "connection failed"
  }
}
