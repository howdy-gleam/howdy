//// Read the Inertia page a response renders, in tests, the way Laravel's
//// `assertInertia` does. It works with `howdy/testing`: send a request
//// through the app as usual, then look at the page's component and props.
////
//// ```gleam
//// import gleam/dynamic/decode
//// import howdy/inertia/testing as inertia_testing
//// import howdy/testing
////
//// pub fn shows_a_user_test() {
////   let page =
////     testing.get("/users/1")
////     |> testing.send(app())
////     |> inertia_testing.page
////
////   assert page.component == "Users/Show"
////   assert inertia_testing.prop(page, "user.name", decode.string) == Ok("Ann")
//// }
//// ```
////
//// A first visit's response is the whole HTML document, and later visits
//// get JSON; `page` reads either. Requests made with `from` and `reload`
//// are Inertia visits, as the browser makes after the first page:
////
//// ```gleam
//// pub fn rejects_a_blank_name_test() {
////   let app = app()
////   let form = testing.get("/users/new") |> testing.send(app) |> inertia_testing.page
////
////   let res =
////     testing.post("/users", json.object([#("name", json.string(""))]))
////     |> inertia_testing.from(form)
////     |> testing.send(app)
////   let page =
////     inertia_testing.follow(res)
////     |> inertia_testing.from(form)
////     |> testing.send(app)
////     |> inertia_testing.page
////
////   assert page.component == "Users/New"
////   assert inertia_testing.errors(page) == [#("name", "must not be empty")]
//// }
//// ```
////
//// Import it under another name, such as `inertia_testing`, so it does not
//// clash with `howdy/testing`.

import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/json
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import howdy/content.{type Content}
import howdy/context.{type Body}
import howdy/flash
import howdy/testing

/// An Inertia page, as the browser receives it.
///
/// `props` holds every prop the response sent, by name. `object` is the
/// whole page object, for anything else in it, such as `mergeProps`:
///
/// ```gleam
/// decode.run(page.object, decode.at(["mergeProps"], decode.list(decode.string)))
/// ```
pub type Page {
  Page(
    component: String,
    props: Dict(String, Dynamic),
    url: String,
    version: String,
    object: Dynamic,
  )
}

/// The page `res` renders: the page object in the HTML of a first visit,
/// or the JSON an Inertia visit gets.
///
/// Panics, failing the test, when the response is not an Inertia page,
/// such as a redirect or an error, and says what it is instead. A page
/// sent with an error status, such as an `inertia.error_page`, is read
/// like any other; check `res.status` for the status.
pub fn page(res: Response(Content)) -> Page {
  let text = case res.status {
    status if status >= 300 && status < 400 || status == 409 ->
      fail("got " <> describe(res, status))
    _ -> testing.text(res)
  }
  let object = case response.get_header(res, "x-inertia") {
    Ok("true") -> text
    _ ->
      case page_script(text), res.status {
        Ok(object), _ -> object
        Error(Nil), 200 ->
          fail("the response is not an Inertia page:\n" <> text)
        Error(Nil), status ->
          fail("got " <> describe(res, status) <> ":\n" <> text)
      }
  }
  case json.parse(object, page_decoder()) {
    Ok(page) -> page
    Error(error) ->
      fail(
        "the page object could not be read ("
        <> string.inspect(error)
        <> "):\n"
        <> object,
      )
  }
}

fn describe(res: Response(Content), status: Int) -> String {
  let header = fn(name) {
    response.get_header(res, name) |> result.map(fn(to) { " to " <> to })
  }
  let target =
    header("location")
    |> result.lazy_or(fn() { header("x-inertia-location") })
    |> result.lazy_or(fn() { header("x-inertia-redirect") })
    |> result.unwrap("")
  case status, response.get_header(res, "x-inertia-version") {
    409, Ok(_) ->
      "a 409: the asset version differs, so the browser would reload" <> target
    _, _ -> "a " <> int.to_string(status) <> target <> ", not a page"
  }
}

/// The JSON in `<script data-page="..." type="application/json">`.
fn page_script(html: String) -> Result(String, Nil) {
  use #(_, rest) <- result.try(string.split_once(html, "<script data-page="))
  use #(_, rest) <- result.try(string.split_once(rest, ">"))
  use #(object, _) <- result.try(string.split_once(rest, "</script>"))
  Ok(object)
}

fn page_decoder() -> Decoder(Page) {
  use component <- decode.field("component", decode.string)
  use props <- decode.field("props", decode.dict(decode.string, decode.dynamic))
  use url <- decode.field("url", decode.string)
  use version <- decode.optional_field(
    "version",
    "",
    decode.optional(decode.string) |> decode.map(option.unwrap(_, "")),
  )
  use object <- decode.then(decode.dynamic)
  decode.success(Page(component:, props:, url:, version:, object:))
}

fn fail(message: String) -> a {
  panic as { "howdy/inertia/testing: " <> message }
}

// -- Props -------------------------------------------------------------------

/// The prop at `path`, decoded. Dots go into objects and numbers into
/// lists, so `"users.0.name"` is the first user's name.
///
/// ```gleam
/// assert inertia_testing.prop(page, "user.name", decode.string) == Ok("Ann")
/// ```
///
/// The error says what was missing or could not be decoded.
pub fn prop(
  page: Page,
  path: String,
  decoder: Decoder(a),
) -> Result(a, String) {
  use value <- result.try(at(page, path))
  decode.run(value, decoder)
  |> result.map_error(fn(errors) {
    "prop " <> path <> " could not be decoded: " <> string.inspect(errors)
  })
}

/// Whether the page has a prop at `path`, which may be inside another
/// prop, as for `prop`. A deferred or optional prop the response left out
/// is not there.
pub fn has(page: Page, path: String) -> Bool {
  result.is_ok(at(page, path))
}

fn at(page: Page, path: String) -> Result(Dynamic, String) {
  case string.split(path, ".") {
    [name, ..rest] -> dict.get(page.props, name) |> result.try(walk(_, rest))
    [] -> Error(Nil)
  }
  |> result.replace_error("the page has no prop " <> path)
}

fn walk(value: Dynamic, path: List(String)) -> Result(Dynamic, Nil) {
  case path {
    [] -> Ok(value)
    [segment, ..rest] -> {
      let in_object =
        decode.run(value, decode.dict(decode.string, decode.dynamic))
        |> result.replace_error(Nil)
        |> result.try(dict.get(_, segment))
      let found = case in_object, int.parse(segment) {
        Ok(found), _ -> Ok(found)
        Error(Nil), Ok(index) if index >= 0 ->
          decode.run(value, decode.list(decode.dynamic))
          |> result.replace_error(Nil)
          |> result.try(fn(items) { list.drop(items, index) |> list.first })
        Error(Nil), _ -> Error(Nil)
      }
      result.try(found, walk(_, rest))
    }
  }
}

/// The validation errors the page shows, by field, as `useForm` reads
/// them: `[#("email", "must be a valid email address")]`, sorted by field.
/// Errors in a named error bag are under its name; read them with `prop`,
/// as in `prop(page, "errors.signup.email", decode.string)`.
pub fn errors(page: Page) -> List(#(String, String)) {
  case dict.get(page.props, "errors") {
    Ok(errors) ->
      decode.run(errors, decode.dict(decode.string, decode.dynamic))
      |> result.unwrap(dict.new())
      |> dict.to_list
      |> list.filter_map(fn(pair) {
        decode.run(pair.1, decode.string)
        |> result.map(fn(message) { #(pair.0, message) })
        |> result.replace_error(Nil)
      })
      |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
    Error(Nil) -> []
  }
}

/// The flash messages the page shows, from `flash.put` before the redirect
/// that led to it.
pub fn flash(page: Page) -> List(flash.Message) {
  let message = {
    use level <- decode.field("level", decode.string)
    use text <- decode.field("text", decode.string)
    case level {
      "info" -> decode.success(flash.Message(flash.Info, text))
      "success" -> decode.success(flash.Message(flash.Success, text))
      "danger" -> decode.success(flash.Message(flash.Danger, text))
      _ -> decode.failure(flash.Message(flash.Info, text), "flash level")
    }
  }
  decode.run(
    page.object,
    decode.at(["flash", "messages"], decode.list(message)),
  )
  |> result.unwrap([])
}

/// The deferred props the page loads after it is shown, in every group.
/// Load them with `reload`, as the browser does:
///
/// ```gleam
/// let page =
///   inertia_testing.reload(page, only: inertia_testing.deferred(page))
///   |> testing.send(app)
///   |> inertia_testing.page
/// ```
pub fn deferred(page: Page) -> List(String) {
  decode.run(
    page.object,
    decode.at(
      ["deferredProps"],
      decode.dict(decode.string, decode.list(decode.string)),
    ),
  )
  |> result.unwrap(dict.new())
  |> dict.values
  |> list.flatten
  |> list.sort(string.compare)
}

// -- Requests ----------------------------------------------------------------

/// Make `req` an Inertia visit from `page`, as the browser makes once the
/// page is showing: a link followed or a form posted from it. It sends
/// the page's asset version and the page as the referer, so
/// `inertia.back` returns to it.
pub fn from(req: Request(Body), page: Page) -> Request(Body) {
  req
  |> request.set_header("x-inertia", "true")
  |> request.set_header("x-inertia-version", page.version)
  |> request.set_header("referer", "http://localhost" <> page.url)
}

/// Reload some of the page's props, as `router.reload({ only })` does,
/// and as the browser does for deferred props. Props not in `only` are
/// left out of the response, except those marked `always`.
pub fn reload(page: Page, only only: List(String)) -> Request(Body) {
  partial(page)
  |> request.set_header("x-inertia-partial-data", string.join(only, ","))
}

/// Reload every prop except those in `except`, as
/// `router.reload({ except })` does.
pub fn reload_except(page: Page, except except: List(String)) -> Request(Body) {
  partial(page)
  |> request.set_header("x-inertia-partial-except", string.join(except, ","))
}

fn partial(page: Page) -> Request(Body) {
  testing.request(http.Get, page.url)
  |> from(page)
  |> request.set_header("x-inertia-partial-component", page.component)
}

/// The request the browser makes next after a redirect: a `GET` of where
/// it points, with the cookies the response set, such as flash messages
/// and validation errors. Make it an Inertia visit with `from` when the
/// request redirected was one.
///
/// Panics when `res` is not a redirect. Cookies of the original request,
/// such as a session, are not carried over; add them with
/// `testing.cookie`.
pub fn follow(res: Response(Content)) -> Request(Body) {
  let to = case response.get_header(res, "location") {
    Ok(to) -> to
    Error(Nil) ->
      case response.get_header(res, "x-inertia-location") {
        Ok(to) -> to
        Error(Nil) -> fail("got " <> describe(res, res.status))
      }
  }
  testing.cookies(res)
  |> list.filter(fn(cookie) { cookie.1 != "" })
  |> list.fold(testing.get(path_of(to)), fn(req, cookie) {
    testing.cookie(req, cookie.0, cookie.1)
  })
}

/// The path and query of a URL, which may be absolute.
fn path_of(url: String) -> String {
  case string.split_once(url, "://") {
    Ok(#(_, rest)) ->
      case string.split_once(rest, "/") {
        Ok(#(_, path)) -> "/" <> path
        Error(Nil) -> "/"
      }
    Error(Nil) -> url
  }
}
