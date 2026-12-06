//// Inertia pages: write controllers as usual and render React, Vue or
//// Svelte page components instead of templates, without building an API.
////
//// Make the configuration once and add the middleware:
////
//// ```gleam
//// import howdy/inertia
////
//// let pages =
////   inertia.new(inertia.React, entry: "assets/app.tsx")
////   |> inertia.title("Acme")
////   |> inertia.flash(app_flash)
////   |> inertia.share(fn(ctx) { [#("auth", current_user_json(ctx))] })
////
//// howdy.new()
//// |> howdy.middleware(inertia.middleware(pages))
//// |> howdy.controller(users())
//// ```
////
//// Then render a page component from any handler:
////
//// ```gleam
//// controller.get("/users/:id", fn(ctx) {
////   inertia.render(ctx, "Users/Show", [#("user", user_json(user))])
//// })
//// ```
////
//// The first visit gets a full HTML document; every visit after that is a
//// JSON request from the Inertia client, answered with the same call. The
//// middleware takes care of the rest of the protocol: asset versions,
//// `303` redirects and `Vary`.

import gleam/dict
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import howdy/content.{type Content}
import howdy/context.{type Body}
import howdy/controller.{type Context, type GuardedContext, type Middleware}
import howdy/flash.{type Flash}
import howdy/inertia/internal/ssr
import howdy/inertia/internal/value
import howdy/inertia/internal/vite
import howdy/inertia/live
import howdy/middleware
import howdy/problem
import howdy/validate.{type FieldError}
import logging

// -- Configuration -----------------------------------------------------------

/// The frontend framework the pages are written in. The Inertia protocol is
/// the same for all three; the framework only changes the tags the page
/// loads while `vite` is running, as React needs its refresh preamble.
pub type Framework {
  React
  Vue
  Svelte
}

/// The parts of the HTML document a layout puts together. `head` holds the
/// tags that load the assets, and with server-side rendering the head
/// elements the page rendered, such as its `<title>`. `app` holds the page:
/// its data and the element it mounts on, already rendered when the server
/// rendered it. Both are HTML and go in as they are. `title` is the
/// configured title as text, and needs escaping.
pub type Root {
  Root(title: String, head: String, app: String)
}

/// How an app renders its pages. Build with `new`.
pub opaque type Inertia {
  Inertia(
    framework: Framework,
    vite: vite.Config,
    title: String,
    layout: fn(Root) -> String,
    share: List(fn(Context) -> List(#(String, Json))),
    share_once: List(#(String, fn(Context) -> Json)),
    flash: Option(Flash),
    messages: fn(Request(Body)) -> problem.Messages,
    encrypt_history: Bool,
    version: Option(String),
    ssr: Option(String),
    error_page: Option(String),
  )
}

/// Pages written for `framework`, loaded from the Vite entry `entry`, such
/// as `"assets/app.tsx"`, relative to the project root as in `vite.config`.
///
/// By default the build is read from `priv/static/build` and served at
/// `/build`, and `priv/hot` tells that the dev server is running; see
/// `build` and `hot_file`.
pub fn new(framework: Framework, entry entry: String) -> Inertia {
  Inertia(
    framework:,
    vite: vite.Config(
      entry:,
      react: framework == React,
      build_directory: "priv/static/build",
      build_url: "/build",
      hot_file: "priv/hot",
    ),
    title: "",
    layout: default_layout,
    share: [],
    share_once: [],
    flash: None,
    messages: fn(_) { problem.english() },
    encrypt_history: False,
    version: None,
    ssr: None,
    error_page: None,
  )
}

/// Where `vite build` writes the assets, and the URL they are served at.
/// Serve the directory yourself, such as with `static.serve`.
pub fn build(
  config: Inertia,
  directory directory: String,
  at url: String,
) -> Inertia {
  let url = case string.ends_with(url, "/") {
    True -> string.drop_end(url, 1)
    False -> url
  }
  Inertia(
    ..config,
    vite: vite.Config(..config.vite, build_directory: directory, build_url: url),
  )
}

/// The file the Vite plugin writes the dev server's URL to while it runs.
/// While it exists, pages load their assets from the dev server, with hot
/// module replacement, instead of from the build.
pub fn hot_file(config: Inertia, path: String) -> Inertia {
  Inertia(..config, vite: vite.Config(..config.vite, hot_file: path))
}

/// The document title until the page sets its own with Inertia's `Head`.
pub fn title(config: Inertia, title: String) -> Inertia {
  Inertia(..config, title:)
}

/// Replace the HTML document around the page, the `app.blade.php` of a
/// Laravel app. The default is a plain HTML5 document with `lang="en"`.
///
/// ```gleam
/// inertia.layout(pages, fn(root) {
///   "<!doctype html><html lang=\"en\" class=\"h-full\"><head>"
///   <> "<title>" <> root.title <> "</title>"
///   <> root.head
///   <> "</head><body class=\"h-full\">" <> root.app <> "</body></html>"
/// })
/// ```
pub fn layout(config: Inertia, layout: fn(Root) -> String) -> Inertia {
  Inertia(..config, layout:)
}

/// Props every page gets, such as the signed-in user. Called once for each
/// page rendered, so keep it cheap. Call `share` again to add more; a page's
/// own props win over shared ones with the same key.
pub fn share(
  config: Inertia,
  props: fn(Context) -> List(#(String, Json)),
) -> Inertia {
  Inertia(..config, share: list.append(config.share, [props]))
}

/// A shared prop the browser keeps once it has it, such as a list of
/// countries every form uses, so later visits neither work it out nor send
/// it again: Laravel's `Inertia::shareOnce`. A full page load sends it
/// afresh.
pub fn share_once(
  config: Inertia,
  key: String,
  value: fn(Context) -> Json,
) -> Inertia {
  Inertia(..config, share_once: list.append(config.share_once, [#(key, value)]))
}

/// Show `howdy/flash` messages on pages and keep validation errors across
/// redirects, both in cookies signed by `flash`.
///
/// A page then gets the flash messages put on the redirect that led to it
/// as Inertia flash data, `{"messages": [{"level": "success", "text": "..."}]}`,
/// and the errors put with `with_errors` as its `errors` prop. Both show
/// once.
pub fn flash(config: Inertia, flash: Flash) -> Inertia {
  Inertia(..config, flash: Some(flash))
}

/// How `with_errors` puts validation problems into words, such as in the
/// request's language with `problem.translated`. English by default.
pub fn error_messages(
  config: Inertia,
  messages: fn(Request(Body)) -> problem.Messages,
) -> Inertia {
  Inertia(..config, messages:)
}

/// Encrypt the browser history of every page, so pages are not readable
/// from history after signing out. Clear it with `clear_history`.
pub fn encrypt_history(config: Inertia) -> Inertia {
  Inertia(..config, encrypt_history: True)
}

/// Use `version` as the asset version instead of a hash of the Vite
/// manifest. When it changes, open pages reload in full on their next visit.
pub fn version(config: Inertia, version: String) -> Inertia {
  Inertia(..config, version: Some(version))
}

/// Show `component` instead of the error when a page visit fails, as
/// Laravel apps do in their exception handler. Without it, Inertia shows a
/// failed visit's raw response in a modal over the page.
///
/// ```gleam
/// let pages =
///   inertia.new(inertia.React, entry: "assets/app.tsx")
///   |> inertia.error_page("Error")
///
/// howdy.new()
/// |> howdy.middleware(inertia.middleware(pages))
/// |> howdy.controller(app_pages())
/// // So that paths no route matches get the page too.
/// |> howdy.not_found(fn(ctx) { controller.status(ctx, 404) })
/// ```
///
/// A `403`, `404`, `429`, `500` or `503` becomes the page, with the status
/// as its `status` prop and the response keeping its status code. That
/// includes handlers that crash, which are logged as `middleware.rescue`
/// logs them. It applies to Inertia visits and to pages the browser loads,
/// never to requests for JSON, and a handler that answers with an Inertia
/// page of its own, such as one sent with `controller.with_status(404)`,
/// keeps it.
pub fn error_page(config: Inertia, component: String) -> Inertia {
  Inertia(..config, error_page: Some(component))
}

/// Render pages to HTML on the server before sending them, so the first
/// visit shows content before any JavaScript runs and search engines see
/// it. The browser then hydrates the page instead of rendering it again.
///
/// Pages are rendered by Inertia's SSR server, a Node process built with
/// `vite build --ssr` and expected at `http://127.0.0.1:13714`; see
/// `ssr_url`. While `vite` runs in development they are rendered by its dev
/// server instead, so there is nothing else to start.
///
/// When the server cannot be reached, answers with an error, or takes more
/// than five seconds, the failure is logged, at most every ten seconds for
/// each page, and the page is rendered in the browser as it would be
/// without SSR. Inertia's own JSON visits are never
/// rendered on the server.
pub fn ssr(config: Inertia) -> Inertia {
  Inertia(..config, ssr: Some("http://127.0.0.1:13714"))
}

/// Render pages on the server, as `ssr` does, with the SSR server at `url`.
pub fn ssr_url(config: Inertia, url: String) -> Inertia {
  let url = case string.ends_with(url, "/") {
    True -> string.drop_end(url, 1)
    False -> url
  }
  Inertia(..config, ssr: Some(url))
}

/// A check for `howdy/health` that whatever renders pages on the server is
/// up: the SSR server's `/health`, or the Vite dev server while it runs.
/// It passes when server-side rendering is off.
///
/// Pages are still served when the renderer is down, just rendered in the
/// browser, so you may not want it to take the app out of a load balancer.
/// Give it a health endpoint of its own for monitoring instead:
///
/// ```gleam
/// howdy.new()
/// |> howdy.health_check(health.new())
/// |> howdy.health_check(
///   health.new()
///   |> health.at("/up/ssr")
///   |> health.check("ssr", inertia.ssr_health_check(pages)),
/// )
/// ```
pub fn ssr_health_check(config: Inertia) -> fn() -> Result(Nil, String) {
  fn() {
    case config.ssr {
      None -> Ok(Nil)
      Some(url) ->
        case vite.assets(config.vite) {
          vite.Dev(url: vite_url) ->
            ssr.ping(vite_url <> "/@vite/client", ssr_ping_timeout)
          _ -> ssr.ping(url <> "/health", ssr_ping_timeout)
        }
    }
  }
}

const ssr_ping_timeout = 1000

// -- Middleware --------------------------------------------------------------

type State {
  State(
    config: Inertia,
    share: fn() -> List(#(String, Json)),
    share_once: List(#(String, fn() -> Json)),
  )
}

/// The middleware that makes `render` work, and answers the parts of the
/// Inertia protocol that are not a page:
///
/// - an Inertia visit made with old assets gets a `409` so the client
///   reloads the page in full;
/// - a `302` after a `PUT`, `PATCH` or `DELETE` becomes a `303`, so the
///   browser follows it with a `GET`;
/// - a redirect to a URL with a `#fragment` becomes a `409` the client can
///   follow without losing the fragment;
/// - every response gets `Vary: X-Inertia`.
///
/// Add it to the app, or to the controllers that render pages.
pub fn middleware(config: Inertia) -> Middleware {
  fn(ctx: Context, next) {
    let req = ctx.request
    let inertia = is_inertia(req)
    let stale = case inertia && req.method == http.Get {
      False -> Error(Nil)
      True -> {
        let version = current_version(config, vite.assets(config.vite))
        let sent =
          request.get_header(req, "x-inertia-version") |> result.unwrap("")
        case sent == version {
          True -> Error(Nil)
          False -> Ok(version)
        }
      }
    }
    let res = case stale {
      Ok(version) ->
        response.new(409)
        |> response.set_body(content.Empty)
        |> response.set_header("x-inertia-location", url_of(req))
        |> response.set_header("x-inertia-version", version)
      Error(Nil) -> {
        let share = fn() {
          list.flat_map(config.share, fn(props) { props(ctx) })
        }
        let share_once =
          list.map(config.share_once, fn(prop) {
            #(prop.0, fn() { prop.1(ctx) })
          })
        let previous = put_state(State(config:, share:, share_once:))
        let res = case config.error_page {
          None -> next(ctx)
          Some(component) -> {
            let _ = take_page_mark()
            let res = middleware.rescue(ctx, next)
            case take_page_mark() || !shows_error_page(req, res.status) {
              True -> res
              False -> error_response(ctx, component, res)
            }
          }
        }
        restore_state(previous)
        case inertia {
          True -> adjust_redirect(req, res)
          False -> res
        }
      }
    }
    vary(res)
  }
}

fn shows_error_page(req: Request(Body), status: Int) -> Bool {
  let page_load = fn() {
    { req.method == http.Get || req.method == http.Head }
    && {
      request.get_header(req, "accept")
      |> result.map(string.contains(_, "text/html"))
      |> result.unwrap(False)
    }
  }
  list.contains([403, 404, 429, 500, 503], status)
  && !precognitive(req)
  && { is_inertia(req) || page_load() }
}

/// The error page in place of `res`, with its status and `retry-after`.
fn error_response(
  ctx: Context,
  component: String,
  res: Response(Content),
) -> Response(Content) {
  let page =
    render(ctx, component, [#("status", json.int(res.status))])
    |> response.set_header("cache-control", "no-store")
  let page = response.Response(..page, status: res.status)
  case response.get_header(res, "retry-after") {
    Ok(after) -> response.set_header(page, "retry-after", after)
    Error(Nil) -> page
  }
}

fn adjust_redirect(req: Request(Body), res: Response(Content)) {
  case res.status, response.get_header(res, "location") {
    301, Ok(location)
    | 302, Ok(location)
    | 303, Ok(location)
    | 307, Ok(location)
    | 308, Ok(location)
    -> {
      case string.contains(location, "#") && !is_prefetch(req) {
        True ->
          response.Response(
            status: 409,
            headers: list.filter(res.headers, fn(h) { h.0 != "location" }),
            body: content.Empty,
          )
          |> response.set_header("x-inertia-redirect", location)
        False ->
          case res.status, req.method {
            302, http.Put | 302, http.Patch | 302, http.Delete ->
              response.Response(..res, status: 303)
            302, http.Other("QUERY") -> response.Response(..res, status: 303)
            _, _ -> res
          }
      }
    }
    _, _ -> res
  }
}

fn vary(res: Response(Content)) -> Response(Content) {
  case response.get_header(res, "vary") {
    Error(Nil) -> response.set_header(res, "vary", "X-Inertia")
    Ok(value) ->
      case string.contains(string.lowercase(value), "x-inertia") {
        True -> res
        False -> response.set_header(res, "vary", value <> ", X-Inertia")
      }
  }
}

// -- Pages -------------------------------------------------------------------

/// A page component and its props, built up with `prop` and the functions
/// after it, then sent with `respond`. For a page with plain props only,
/// `render` does it in one call.
pub opaque type Page {
  Page(
    component: String,
    props: List(Prop),
    errors: List(#(String, String)),
    encrypt_history: Option(Bool),
    clear_history: Bool,
    ssr: Bool,
    live: List(#(String, List(live.Listener))),
    throttles: List(#(String, Int)),
    head: List(String),
  )
}

type Prop {
  Prop(
    key: String,
    value: fn() -> Json,
    load: Load,
    merge: Merge,
    once: Once,
    scroll: Option(Pagination),
    /// Fields that identify an item when merging, such as `id`.
    match_on: List(String),
    /// Declared a page of results by `howdy/inertia/typed`, so it must
    /// have `scroll`.
    paginated: Bool,
  )
}

type Once {
  NotOnce
  /// Kept by the browser, for `ttl` seconds if given.
  Once(ttl: Option(Int))
}

fn plain(key: String, value: fn() -> Json, load: Load, merge: Merge) -> Prop {
  Prop(
    key:,
    value:,
    load:,
    merge:,
    once: NotOnce,
    scroll: None,
    match_on: [],
    paginated: False,
  )
}

type Load {
  /// Sent on full visits, and on partial reloads that ask for it.
  Eager
  /// Sent only on partial reloads that ask for it.
  Optional
  /// Left out of full visits; the client asks for it straight after.
  Deferred(group: String)
  /// Sent with every response, whatever a partial reload asks for.
  Always
}

type Merge {
  Replace
  Append
  Prepend
  DeepMerge
}

/// Render `component` with `props`, the equivalent of Laravel's
/// `Inertia::render`. `component` is the page's path under the client's
/// pages directory, such as `"Users/Show"`.
///
/// ```gleam
/// inertia.render(ctx, "Users/Show", [#("user", user_json(user))])
/// ```
pub fn render(
  ctx: GuardedContext(guarded),
  component: String,
  props: List(#(String, Json)),
) -> Response(Content) {
  list.fold(props, page(component), fn(page, pair) {
    prop(page, pair.0, pair.1)
  })
  |> respond(ctx)
}

/// Start a page for `component`. Add props, then `respond`.
///
/// ```gleam
/// inertia.page("Users/Index")
/// |> inertia.prop("users", json.array(users, user_json))
/// |> inertia.defer("stats", fn() { stats_json(load_stats()) })
/// |> inertia.respond(ctx)
/// ```
pub fn page(component: String) -> Page {
  Page(
    component:,
    props: [],
    errors: [],
    encrypt_history: None,
    clear_history: False,
    ssr: True,
    live: [],
    throttles: [],
    head: [],
  )
}

fn add(page: Page, key: String, value: fn() -> Json, load: Load, merge: Merge) {
  push(page, plain(key, value, load, merge))
}

fn push(page: Page, prop: Prop) -> Page {
  Page(..page, props: [prop, ..page.props])
}

/// A prop. Adding a key twice keeps the last value.
pub fn prop(page: Page, key: String, value: Json) -> Page {
  add(page, key, fn() { value }, Eager, Replace)
}

/// A prop worked out only when it is sent, so a partial reload that asks for
/// other props does not pay for it.
pub fn computed(page: Page, key: String, value: fn() -> Json) -> Page {
  add(page, key, value, Eager, Replace)
}

/// A prop sent only when a partial reload asks for it by name, such as
/// `router.reload({ only: ["users"] })`; never on the first visit.
pub fn optional(page: Page, key: String, value: fn() -> Json) -> Page {
  add(page, key, value, Optional, Replace)
}

/// A prop left out of the first response so the page shows sooner. The
/// client asks for it as soon as the page has loaded; show a placeholder
/// with Inertia's `Deferred` component until then.
pub fn defer(page: Page, key: String, value: fn() -> Json) -> Page {
  add(page, key, value, Deferred("default"), Replace)
}

/// Like `defer`, but the props in each `group` are fetched in a request of
/// their own, so a slow one does not hold up the rest.
pub fn defer_in(
  page: Page,
  key: String,
  group group: String,
  value value: fn() -> Json,
) -> Page {
  add(page, key, value, Deferred(group), Replace)
}

/// A prop sent with every response, even partial reloads that do not ask
/// for it.
pub fn always(page: Page, key: String, value: Json) -> Page {
  add(page, key, fn() { value }, Always, Replace)
}

// -- How props combine ---------------------------------------------------
//
// These change a prop the page already has, named by its key, so they work
// with any of the functions above: a deferred prop can merge, an optional
// one can be kept by the browser, and so on.

/// Append what a partial reload sends for the list prop `key` to the list
/// the page has, instead of replacing it: for "load more". Laravel's
/// `->merge()`.
///
/// ```gleam
/// inertia.page("Feed")
/// |> inertia.defer("posts", fn() { posts_json(latest()) })
/// |> inertia.merge("posts")
/// ```
pub fn merge(page: Page, key: String) -> Page {
  modify(page, key, "merge", fn(prop) { Prop(..prop, merge: Append) })
}

/// Like `merge`, but the new items go before the ones the page has.
pub fn prepend(page: Page, key: String) -> Page {
  modify(page, key, "prepend", fn(prop) { Prop(..prop, merge: Prepend) })
}

/// Merge what a partial reload sends for the object prop `key` into the
/// one the page has, nested objects and lists included.
pub fn deep_merge(page: Page, key: String) -> Page {
  modify(page, key, "deep_merge", fn(prop) { Prop(..prop, merge: DeepMerge) })
}

/// When merging the prop `key`, replace an item the page has with the new
/// item that has the same `field`, such as `"id"`, instead of adding it
/// again. Laravel's `->matchOn()`. For a `deep_merge` prop, `field` may
/// be a path into it, such as `"comments.id"`. Give it again for more
/// fields.
///
/// ```gleam
/// |> inertia.prop("users", json.array(users, user_json))
/// |> inertia.merge("users")
/// |> inertia.match_on("users", "id")
/// ```
pub fn match_on(page: Page, key: String, field: String) -> Page {
  modify(page, key, "match_on", fn(prop) {
    Prop(..prop, match_on: list.append(prop.match_on, [field]))
  })
}

/// Let the browser keep the prop `key` once it has it: later visits to
/// pages with the same prop neither work it out nor send it again, as
/// Laravel's `Inertia::once`. A full page load, or a reload that asks for
/// it by name, sends it afresh. A deferred prop kept this way is not
/// deferred again either.
///
/// ```gleam
/// |> inertia.computed("plans", fn() { plans_json(load_plans(db)) })
/// |> inertia.once("plans")
/// ```
pub fn once(page: Page, key: String) -> Page {
  modify(page, key, "once", fn(prop) { Prop(..prop, once: Once(None)) })
}

/// Like `once`, but the browser asks for the prop again after `seconds`.
pub fn once_for(page: Page, key: String, seconds seconds: Int) -> Page {
  modify(page, key, "once_for", fn(prop) {
    Prop(..prop, once: Once(Some(seconds)))
  })
}

/// Change the prop `key`, which the page must already have.
fn modify(page: Page, key: String, name: String, change: fn(Prop) -> Prop) {
  case list.any(page.props, fn(prop) { prop.key == key }) {
    False ->
      panic as {
        "howdy/inertia: "
        <> name
        <> "(\""
        <> key
        <> "\") names a prop the page does not have; add it first, with prop, defer or another"
      }
    True ->
      Page(
        ..page,
        props: list.map(page.props, fn(prop) {
          case prop.key == key {
            True -> change(prop)
            False -> prop
          }
        }),
      )
  }
}

/// Which page of results a `scroll` prop holds, and which come before and
/// after it. Build with `page_numbers` or `cursors`.
pub opaque type Pagination {
  Pagination(page_name: String, current: Json, previous: Json, next: Json)
}

/// Page `current` of `last`, numbered from 1. The browser asks for the next
/// page as `?page=3`; see `page_name`. When the number of pages is not
/// known, give `last: current + 1` while there are more.
pub fn page_numbers(current current: Int, last last: Int) -> Pagination {
  let previous = case current > 1 {
    True -> json.int(current - 1)
    False -> json.null()
  }
  let next = case current < last {
    True -> json.int(current + 1)
    False -> json.null()
  }
  Pagination(page_name: "page", current: json.int(current), previous:, next:)
}

/// Pages identified by cursors, such as the id of the last row, for keyset
/// pagination. `None` means there is no page that way.
pub fn cursors(
  current current: Option(String),
  previous previous: Option(String),
  next next: Option(String),
) -> Pagination {
  let cursor = fn(value) { json.nullable(value, json.string) }
  Pagination(
    page_name: "cursor",
    current: cursor(current),
    previous: cursor(previous),
    next: cursor(next),
  )
}

/// The query parameter the browser asks for other pages with, `page` or
/// `cursor` by default. Give each scroll prop on a page its own.
pub fn page_name(pagination: Pagination, name: String) -> Pagination {
  Pagination(..pagination, page_name: name)
}

/// Make the list prop `key` a page of results for Inertia's
/// `InfiniteScroll` component, which loads the next or previous page as
/// the visitor scrolls and adds it to what the page has, as Laravel's
/// `Inertia::scroll`. The prop is sent as `{"data": items}`.
///
/// ```gleam
/// use page <- query.int_or(ctx, "page", default: 1)
/// let #(users, last) = users.page(db, page, per_page: 20)
/// inertia.page("Users/Index")
/// |> inertia.prop("users", json.array(users, user_json))
/// |> inertia.scroll("users", inertia.page_numbers(current: page, last:))
/// |> inertia.respond(ctx)
/// ```
///
/// Add the prop with `defer` to load the first page after the page shows,
/// and `match_on` to replace items that come again instead of repeating
/// them.
pub fn scroll(page: Page, key: String, pagination: Pagination) -> Page {
  modify(page, key, "scroll", fn(prop) {
    Prop(..prop, scroll: Some(pagination))
  })
}

/// Make a prop live: the browser reloads it whenever one of `listeners`
/// hears its event, or takes the new value the event carries. See
/// `howdy/inertia/live` for serving the socket and broadcasting.
///
/// ```gleam
/// |> inertia.prop("order", order_json(order))
/// |> inertia.live("order", on: [live.on(live.private("orders." <> id), ["OrderUpdated"])])
/// ```
pub fn live(
  page: Page,
  key: String,
  on listeners: List(live.Listener),
) -> Page {
  Page(..page, live: list.key_set(page.live, key, listeners))
}

/// Reload a live prop at most once every `milliseconds`, instead of the
/// client's default of once a second.
pub fn live_throttle(page: Page, key: String, milliseconds: Int) -> Page {
  Page(..page, throttles: list.key_set(page.throttles, key, milliseconds))
}

/// Validation errors to show on this page, by field. Usually errors arrive
/// through a redirect, with `with_errors`; this is for answering a form post
/// with the page directly.
pub fn errors(page: Page, errors: List(#(String, String))) -> Page {
  Page(..page, errors: list.append(page.errors, errors))
}

/// Encrypt this page's browser history, whatever the configuration says.
pub fn encrypt(page: Page) -> Page {
  Page(..page, encrypt_history: Some(True))
}

/// Clear the browser history the client has encrypted, such as on the page
/// shown after signing out.
pub fn clear_history(page: Page) -> Page {
  Page(..page, clear_history: True)
}

/// Render this page in the browser even when the app renders pages on the
/// server, such as a page built around a library that needs the DOM.
pub fn without_ssr(page: Page) -> Page {
  Page(..page, ssr: False)
}

/// A `<meta>` tag for the page's `<head>`, such as a description or an
/// Open Graph tag for link previews, the way Laravel apps pass view data
/// to the root template. Names starting `og:` or `article:` are written as
/// `property`, as Open Graph wants; others as `name`. Both values are
/// escaped.
///
/// ```gleam
/// inertia.page("Posts/Show")
/// |> inertia.prop("post", post_json(post))
/// |> inertia.meta("description", post.summary)
/// |> inertia.meta("og:title", post.title)
/// |> inertia.respond(ctx)
/// ```
///
/// Tags from the Gleam side are in the HTML of a first visit, which is what
/// search engines and link previews read. Later Inertia visits don't
/// change the `<head>`; use the frontend's `<Head>` component for tags
/// that should follow the visitor around the app.
pub fn meta(page: Page, name: String, content: String) -> Page {
  let attribute = case
    string.starts_with(name, "og:") || string.starts_with(name, "article:")
  {
    True -> "property"
    False -> "name"
  }
  head(
    page,
    "<meta "
      <> attribute
      <> "=\""
      <> vite.attribute(name)
      <> "\" content=\""
      <> vite.attribute(content)
      <> "\">",
  )
}

/// Add `html` to the page's `<head>` on a first visit, such as a canonical
/// link. It is written as it is, so escape anything that came from a
/// visitor; `meta` does that for meta tags.
pub fn head(page: Page, html: String) -> Page {
  Page(..page, head: list.append(page.head, [html]))
}

/// Send the page: the HTML document on a first visit, the page as JSON to
/// the Inertia client after that.
pub fn respond(page: Page, ctx: GuardedContext(guarded)) -> Response(Content) {
  let state = require_state("inertia.respond")
  check_paginated(page)
  mark_page()
  // A prefetch is not a visit: it must leave the flash for the real one.
  case state.config.flash, is_prefetch(ctx.request) {
    Some(flash), False -> {
      use messages <- flash.take(ctx, flash)
      use errors <- flash.take(ctx, errors_flash(flash))
      send(page, ctx, state, messages, list.flat_map(errors, decode_errors))
    }
    _, _ -> send(page, ctx, state, [], [])
  }
}

/// A prop `howdy/inertia/typed` declared a page of results is typed as
/// `{data: items}` in the browser, which only `scroll` sends.
fn check_paginated(page: Page) -> Nil {
  case
    list.find(page.props, fn(prop) { prop.paginated && prop.scroll == None })
  {
    Ok(prop) ->
      panic as {
        "howdy/inertia: "
        <> prop.key
        <> " is declared paginated, so add inertia.scroll(\""
        <> prop.key
        <> "\", ...) to the page"
      }
    Error(Nil) -> Nil
  }
}

/// Mark a prop as declared a page of results, for `howdy/inertia/typed`.
@internal
pub fn declare_paginated(page: Page, key: String) -> Page {
  modify(page, key, "paginated", fn(prop) { Prop(..prop, paginated: True) })
}

type Partial {
  Partial(only: Option(List(String)), except: List(String))
}

/// One field's error, in the bag the form that sent it asked for.
type StoredError {
  StoredError(bag: Option(String), field: String, message: String)
}

fn send(
  page: Page,
  ctx: GuardedContext(guarded),
  state: State,
  messages: List(flash.Message),
  stored: List(StoredError),
) -> Response(Content) {
  let config = state.config
  let req = ctx.request
  let inertia = is_inertia(req)
  let assets = vite.assets(config.vite)

  let partial = case inertia {
    False -> None
    True ->
      case request.get_header(req, "x-inertia-partial-component") {
        Ok(component) if component == page.component ->
          Some(Partial(
            only: list_header(req, "x-inertia-partial-data")
              |> option.from_result,
            except: list_header(req, "x-inertia-partial-except")
              |> result.unwrap([]),
          ))
        _ -> None
      }
  }
  let reset = list_header(req, "x-inertia-reset") |> result.unwrap([])

  let shared = state.share()
  let shared_once = state.share_once
  let bag = request.get_header(req, "x-inertia-error-bag") |> option.from_result
  let errors =
    list.append(
      stored,
      list.map(page.errors, fn(error) { StoredError(bag, error.0, error.1) }),
    )
  let props =
    list.flatten([
      [plain("errors", fn() { errors_json(errors) }, Always, Replace)],
      list.map(shared, fn(prop) {
        plain(prop.0, fn() { prop.1 }, Eager, Replace)
      }),
      list.map(shared_once, fn(prop) {
        Prop(..plain(prop.0, prop.1, Eager, Replace), once: Once(None))
      }),
      list.reverse(page.props),
    ])
    |> last_wins

  let resolved =
    resolve(
      props,
      Asked(
        inertia:,
        partial:,
        reset:,
        except_once: list_header(req, "x-inertia-except-once-props")
          |> result.unwrap([]),
        prepend: request.get_header(
          req,
          "x-inertia-infinite-scroll-merge-intent",
        )
          == Ok("prepend"),
        now: now_ms(),
      ),
    )
  let shared_keys =
    list.append(
      list.map(shared, fn(prop) { prop.0 }),
      list.map(shared_once, fn(prop) { prop.0 }),
    )
    |> list.unique
  let live_props =
    list.filter_map(page.live, fn(entry) {
      let #(key, listeners) = entry
      let listed = case partial {
        None -> True
        Some(partial) -> wanted(key, partial)
      }
      case listed {
        False -> Error(Nil)
        True ->
          Ok(#(
            key,
            json.object([
              #("listeners", live.listeners_json(listeners)),
              ..case list.key_find(page.throttles, key) {
                Ok(throttle) -> [#("throttle", json.int(throttle))]
                Error(Nil) -> []
              }
            ]),
          ))
      }
    })

  let encrypt = option.unwrap(page.encrypt_history, config.encrypt_history)
  let page_json =
    json.object(
      list.flatten([
        [
          #("component", json.string(page.component)),
          #("props", json.object(resolved.props)),
          #("url", json.string(url_of(req))),
          #("version", json.string(current_version(config, assets))),
        ],
        flag("encryptHistory", encrypt),
        flag("clearHistory", page.clear_history),
        keys("mergeProps", resolved.merge),
        keys("prependProps", resolved.prepend),
        keys("deepMergeProps", resolved.deep_merge),
        keys("matchPropsOn", resolved.match),
        keys("sharedProps", shared_keys),
        case resolved.deferred {
          [] -> []
          groups -> [
            #(
              "deferredProps",
              json.object(
                list.map(groups, fn(group) {
                  #(group.0, json.array(group.1, json.string))
                }),
              ),
            ),
          ]
        },
        object("onceProps", resolved.once),
        object("scrollProps", resolved.scroll),
        object("liveProps", live_props),
        case messages {
          [] -> []
          messages -> [#("flash", flash_json(messages))]
        },
      ]),
    )

  case inertia {
    True ->
      controller.json(ctx, page_json)
      |> response.set_header("x-inertia", "true")
    False -> {
      let page_text = json.to_string(page_json)
      let #(rendered_head, app) = case server_render(config, page, assets) {
        None -> #([], client_app(page_text))
        Some(endpoint) ->
          case ssr.render(endpoint, page_text, ssr_timeout) {
            Ok(Some(rendered)) -> #(rendered.head, rendered.body)
            Ok(None) -> #([], client_app(page_text))
            Error(reason) -> {
              // While the renderer is down every request fails; say so for
              // each page every ten seconds rather than on every request.
              case warn_at_most_every("ssr:" <> page.component, 10_000) {
                True ->
                  logging.log(
                    logging.Warning,
                    "howdy/inertia: "
                      <> page.component
                      <> " is rendered in the browser instead: "
                      <> reason,
                  )
                False -> Nil
              }
              #([], client_app(page_text))
            }
          }
      }
      let head =
        [
          vite.tags(config.vite, assets),
          ..list.append(page.head, rendered_head)
        ]
        |> string.join("\n")
      controller.html(
        ctx,
        config.layout(Root(title: config.title, head:, app:)),
      )
    }
  }
}

/// What the request asks of the props.
type Asked {
  Asked(
    inertia: Bool,
    partial: Option(Partial),
    reset: List(String),
    /// Once props the browser already has.
    except_once: List(String),
    /// Whether infinite scroll is loading the page before, not after.
    prepend: Bool,
    now: Int,
  )
}

type Resolved {
  Resolved(
    props: List(#(String, Json)),
    merge: List(String),
    prepend: List(String),
    deep_merge: List(String),
    match: List(String),
    deferred: List(#(String, List(String))),
    once: List(#(String, Json)),
    scroll: List(#(String, Json)),
  )
}

fn resolve(props: List(Prop), request: Asked) -> Resolved {
  let Asked(partial:, ..) = request
  let empty =
    Resolved(
      props: [],
      merge: [],
      prepend: [],
      deep_merge: [],
      match: [],
      deferred: [],
      once: [],
      scroll: [],
    )
  let resolved =
    list.fold(props, empty, fn(acc, prop) {
      let send = case prop.load, partial {
        Always, _ -> True
        Eager, None -> True
        Optional, None | Deferred(_), None -> False
        _, Some(partial) -> wanted(prop.key, partial)
      }
      let deferred = case prop.load, partial {
        Deferred(group), None -> Some(group)
        _, _ -> None
      }
      // A once prop the browser has is neither sent nor deferred again,
      // unless a reload asks for it by name. Its metadata still is, so the
      // browser keeps it.
      let kept = case prop.once, request.inertia {
        Once(_), True ->
          list.contains(request.except_once, prop.key)
          && !named(prop.key, partial)
        _, _ -> False
      }
      let acc = case prop.once, send || option.is_some(deferred) {
        Once(ttl), True if kept || send -> {
          let expires = case ttl {
            Some(seconds) -> json.int(request.now + seconds * 1000)
            None -> json.null()
          }
          Resolved(..acc, once: [
            #(
              prop.key,
              json.object([
                #("prop", json.string(prop.key)),
                #("expiresAt", expires),
              ]),
            ),
            ..acc.once
          ])
        }
        _, _ -> acc
      }
      case kept, send, deferred {
        True, _, _ -> acc
        False, True, _ -> sent(acc, prop, request)
        False, False, Some(group) ->
          Resolved(..acc, deferred: add_to_group(acc.deferred, group, prop.key))
        False, False, None -> acc
      }
    })
  Resolved(
    props: list.reverse(resolved.props),
    merge: list.reverse(resolved.merge),
    prepend: list.reverse(resolved.prepend),
    deep_merge: list.reverse(resolved.deep_merge),
    match: list.reverse(resolved.match),
    deferred: list.reverse(resolved.deferred)
      |> list.map(fn(group) { #(group.0, list.reverse(group.1)) }),
    once: list.reverse(resolved.once),
    scroll: list.reverse(resolved.scroll),
  )
}

/// Add a prop the response sends, with how the browser combines it.
fn sent(acc: Resolved, prop: Prop, request: Asked) -> Resolved {
  let resetting = list.contains(request.reset, prop.key)
  let value = case prop.scroll {
    None -> prop.value()
    Some(_) -> json.object([#("data", prop.value())])
  }
  let value = case request.partial {
    Some(partial) -> nested(prop.key, value, partial)
    None -> value
  }
  let acc = Resolved(..acc, props: [#(prop.key, value), ..acc.props])
  // Where the items to merge are: the prop, or a scroll prop's data.
  let #(path, merge) = case prop.scroll {
    None -> #(prop.key, prop.merge)
    Some(_) if request.prepend -> #(prop.key <> ".data", Prepend)
    Some(_) -> #(prop.key <> ".data", Append)
  }
  let acc = case merge, resetting {
    _, True | Replace, _ -> acc
    Append, False -> Resolved(..acc, merge: [path, ..acc.merge])
    Prepend, False -> Resolved(..acc, prepend: [path, ..acc.prepend])
    DeepMerge, False -> Resolved(..acc, deep_merge: [path, ..acc.deep_merge])
  }
  let acc = case merge, resetting {
    _, True | Replace, _ -> acc
    _, False ->
      Resolved(
        ..acc,
        match: list.fold(prop.match_on, acc.match, fn(match, field) {
          [path <> "." <> field, ..match]
        }),
      )
  }
  case prop.scroll {
    None -> acc
    Some(pagination) ->
      Resolved(..acc, scroll: [
        #(
          prop.key,
          json.object([
            #("pageName", json.string(pagination.page_name)),
            #("previousPage", pagination.previous),
            #("nextPage", pagination.next),
            #("currentPage", pagination.current),
            #("reset", json.bool(resetting)),
          ]),
        ),
        ..acc.scroll
      ])
  }
}

// -- Nested partial reloads --------------------------------------------------

/// The part of the prop `key` that a partial reload naming nested paths,
/// such as `auth.user` or `auth.user.permissions`, asks for: only those
/// under `only`, none of those under `except`. The browser merges it into
/// the prop it has, so the rest stays as it was.
fn nested(key: String, value: Json, partial: Partial) -> Json {
  let only = case partial.only {
    None -> []
    Some(paths) ->
      case list.contains(paths, key) {
        True -> []
        False -> below(key, paths)
      }
  }
  let except = below(key, partial.except)
  case only, except {
    [], [] -> value
    _, _ ->
      case json.parse(json.to_string(value), decode.dynamic) {
        Ok(read) -> pick(read, only, except)
        // Never the case for JSON this module wrote; send it whole.
        Error(_) -> value
      }
  }
}

/// The paths in `paths` inside the prop `key`, split into segments:
/// `auth.user.name` is `["user", "name"]` inside `auth`.
fn below(key: String, paths: List(String)) -> List(List(String)) {
  list.filter_map(paths, fn(path) {
    case string.split(path, ".") {
      [first, _, ..] as segments if first == key -> Ok(list.drop(segments, 1))
      _ -> Error(Nil)
    }
  })
}

/// `value` with only the fields `only` leads to, all of them when it is
/// empty, and without those `except` names. A value that is not an object,
/// such as a list, is kept whole.
fn pick(
  value: Dynamic,
  only: List(List(String)),
  except: List(List(String)),
) -> Json {
  case decode.run(value, decode.dict(decode.string, decode.dynamic)) {
    Error(_) -> value.from_dynamic(value)
    Ok(fields) ->
      dict.to_list(fields)
      |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
      |> list.filter_map(fn(field) {
        let #(name, value) = field
        let only_here = inside(name, only)
        let except_here = inside(name, except)
        let selected = only == [] || only_here != []
        let removed = list.contains(except_here, [])
        case selected && !removed {
          False -> Error(Nil)
          True -> {
            // A path that ends here selects the whole field.
            let only_rest = case list.contains(only_here, []) {
              True -> []
              False -> only_here
            }
            case only_rest, except_here {
              [], [] -> Ok(#(name, value.from_dynamic(value)))
              _, _ -> Ok(#(name, pick(value, only_rest, except_here)))
            }
          }
        }
      })
      |> json.object
  }
}

/// The rest of each path in `paths` that starts at `name`.
fn inside(name: String, paths: List(List(String))) -> List(List(String)) {
  list.filter_map(paths, fn(path) {
    case path {
      [first, ..rest] if first == name -> Ok(rest)
      _ -> Error(Nil)
    }
  })
}

/// Whether a partial reload names `key` in its `only` list.
fn named(key: String, partial: Option(Partial)) -> Bool {
  case partial {
    Some(Partial(only: Some(keys), ..)) -> list.contains(keys, key)
    _ -> False
  }
}

/// Whether a partial reload asks for `key`, or part of it, such as
/// `auth.user`; `nested` then picks out the part.
fn wanted(key: String, partial: Partial) -> Bool {
  let only = case partial.only {
    None -> True
    Some(paths) ->
      list.any(paths, fn(path) {
        path == key || string.starts_with(path, key <> ".")
      })
  }
  only && !list.contains(partial.except, key)
}

fn add_to_group(
  groups: List(#(String, List(String))),
  group: String,
  key: String,
) -> List(#(String, List(String))) {
  case list.key_find(groups, group) {
    Ok(keys) -> list.key_set(groups, group, [key, ..keys])
    Error(Nil) -> [#(group, [key]), ..groups]
  }
}

/// Each key once, at its first position, with its last value.
fn last_wins(props: List(Prop)) -> List(Prop) {
  let latest =
    list.fold(props, dict.new(), fn(latest, prop) {
      dict.insert(latest, prop.key, prop)
    })
  let #(_, ordered) =
    list.fold(props, #(dict.new(), []), fn(acc, prop) {
      let #(seen, ordered) = acc
      case dict.has_key(seen, prop.key), dict.get(latest, prop.key) {
        False, Ok(prop) -> #(dict.insert(seen, prop.key, Nil), [prop, ..ordered])
        _, _ -> acc
      }
    })
  list.reverse(ordered)
}

fn flag(name: String, value: Bool) -> List(#(String, Json)) {
  case value {
    True -> [#(name, json.bool(True))]
    False -> []
  }
}

fn object(
  name: String,
  fields: List(#(String, Json)),
) -> List(#(String, Json)) {
  case fields {
    [] -> []
    fields -> [#(name, json.object(fields))]
  }
}

fn keys(name: String, keys: List(String)) -> List(#(String, Json)) {
  case keys {
    [] -> []
    keys -> [#(name, json.array(keys, json.string))]
  }
}

fn flash_json(messages: List(flash.Message)) -> Json {
  json.object([
    #(
      "messages",
      json.array(messages, fn(message) {
        json.object([
          #("level", json.string(level_name(message.level))),
          #("text", json.string(message.text)),
        ])
      }),
    ),
  ])
}

fn level_name(level: flash.Level) -> String {
  case level {
    flash.Info -> "info"
    flash.Success -> "success"
    flash.Danger -> "danger"
  }
}

/// The `errors` prop: the first message for each field, and the errors of a
/// form that asked for an error bag under the bag's name.
fn errors_json(errors: List(StoredError)) -> Json {
  let fields = fn(errors: List(StoredError)) {
    list.fold(errors, [], fn(acc, error) {
      case list.key_find(acc, error.field) {
        Ok(_) -> acc
        Error(Nil) -> [#(error.field, json.string(error.message)), ..acc]
      }
    })
    |> list.reverse
  }
  let bags =
    list.filter_map(errors, fn(error) { option.to_result(error.bag, Nil) })
    |> list.unique
  json.object(list.append(
    fields(list.filter(errors, fn(error) { error.bag == None })),
    list.map(bags, fn(bag) {
      #(
        bag,
        json.object(
          fields(list.filter(errors, fn(error) { error.bag == Some(bag) })),
        ),
      )
    }),
  ))
}

const ssr_timeout = 5000

/// Where to render the page on the server, if anywhere: Vite's dev
/// endpoint while it runs, otherwise the SSR server.
fn server_render(
  config: Inertia,
  page: Page,
  assets: vite.Assets,
) -> Option(String) {
  case config.ssr, page.ssr, assets {
    Some(_), True, vite.Dev(url:) -> Some(url <> "/__inertia_ssr")
    Some(url), True, _ -> Some(url <> "/render")
    _, _, _ -> None
  }
}

/// The page for the client to render: its data, and the element to mount on.
fn client_app(page_json: String) -> String {
  "<script data-page=\"app\" type=\"application/json\">"
  <> script_safe(page_json)
  <> "</script>\n<div id=\"app\"></div>"
}

fn default_layout(root: Root) -> String {
  // A page rendered on the server brings its own title.
  let title = case string.contains(root.head, "<title") {
    True -> ""
    False -> "<title>" <> vite.attribute(root.title) <> "</title>\n"
  }
  "<!doctype html>
<html lang=\"en\">
<head>
<meta charset=\"utf-8\">
<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
" <> title <> root.head <> "
</head>
<body>
" <> root.app <> "
</body>
</html>
"
}

/// JSON that cannot end the script element it sits in: `<` only appears
/// inside strings, where `<` means the same.
fn script_safe(json: String) -> String {
  string.replace(json, "<", "\\u003c")
}

// -- Redirects ---------------------------------------------------------------

/// Redirect to `url` in the app. After a `PUT`, `PATCH` or `DELETE` the
/// middleware turns it into the `303` Inertia needs.
///
/// ```gleam
/// inertia.redirect(ctx, to: "/users")
/// |> flash.put(app_flash, flash.Success, "User created")
/// ```
pub fn redirect(
  _ctx: GuardedContext(guarded),
  to url: String,
) -> Response(Content) {
  response.new(302)
  |> response.set_header("location", url)
  |> response.set_body(content.Empty)
}

/// Redirect to the page the request came from, as Laravel's `back()`, or
/// to `/` when the browser did not say. Only the path and query are kept,
/// so this never leaves the app.
pub fn back(ctx: GuardedContext(guarded)) -> Response(Content) {
  let to =
    request.get_header(ctx.request, "referer")
    |> result.try(uri.parse)
    |> result.map(fn(referer) {
      let path = case referer.path {
        "/" <> rest ->
          case string.starts_with(rest, "/") {
            True -> "/"
            False -> "/" <> rest
          }
        _ -> "/"
      }
      case referer.query {
        Some(query) -> path <> "?" <> query
        None -> path
      }
    })
    |> result.unwrap("/")
  redirect(ctx, to:)
}

/// Send the browser to `url` with a full page load, such as to another site
/// or a page of the app that is not an Inertia page. Inertia's client
/// would otherwise try to load it as a page.
pub fn location(
  ctx: GuardedContext(guarded),
  url: String,
) -> Response(Content) {
  case is_inertia(ctx.request) {
    True ->
      response.new(409)
      |> response.set_header("x-inertia-location", url)
      |> response.set_body(content.Empty)
    False -> redirect(ctx, to: url)
  }
}

/// Keep validation errors for the page the response redirects to, which
/// gets them as its `errors` prop: Laravel's `back()->withErrors($errors)`.
/// The first error for each field is kept. Needs `flash` in the
/// configuration.
///
/// ```gleam
/// case signup(fields) {
///   Ok(signup) -> ...
///   Error(errors) -> inertia.back(ctx) |> inertia.with_errors(ctx, errors)
/// }
/// ```
///
/// A form that names an error bag, `useForm(...).post(url, { errorBag:
/// "signup" })`, gets its errors under that name.
pub fn with_errors(
  res: Response(Content),
  ctx: GuardedContext(guarded),
  errors: List(FieldError),
) -> Response(Content) {
  let state = require_state("inertia.with_errors")
  let messages = state.config.messages(ctx.request)
  put_errors(
    res,
    ctx,
    state,
    list.map(errors, fn(error) {
      #(error.field, problem.message(error.problem, messages))
    }),
  )
}

/// Keep one error, already in words, for the page the response redirects
/// to, such as `"These credentials do not match our records."`.
pub fn with_error(
  res: Response(Content),
  ctx: GuardedContext(guarded),
  field field: String,
  message message: String,
) -> Response(Content) {
  put_errors(res, ctx, require_state("inertia.with_error"), [#(field, message)])
}

/// Go on with a valid input, or send the browser back to the form with the
/// errors, as `back` and `with_errors` do. It also answers Precognition,
/// the live validation of `useForm(...).withPrecognition(...)`:
///
/// ```gleam
/// controller.post("/users", fn(ctx) {
///   use input <- body.json(ctx, new_user_decoder())
///   use user <- inertia.validate(ctx, validate_user(input))
///   create_user(db, user)
///   inertia.redirect(ctx, to: "/users")
/// })
/// ```
///
/// A Precognition request only asks whether the input is valid, as the
/// user types, so `next` never runs for one and nothing is saved. It gets
/// a `204` when the input is valid, or a `422` with the errors, only for
/// the fields the form asked about.
pub fn validate(
  ctx: GuardedContext(guarded),
  result: validate.Result(a),
  next: fn(a) -> Response(Content),
) -> Response(Content) {
  case precognitive(ctx.request), result {
    True, result -> precognition(ctx, result)
    False, Ok(value) -> next(value)
    False, Error(errors) -> back(ctx) |> with_errors(ctx, errors)
  }
}

fn precognitive(req: Request(body)) -> Bool {
  request.get_header(req, "precognition") == Ok("true")
}

fn precognition(
  ctx: GuardedContext(guarded),
  result: validate.Result(a),
) -> Response(Content) {
  let errors = case result {
    Ok(_) -> []
    Error(errors) -> errors
  }
  let errors = case
    request.get_header(ctx.request, "precognition-validate-only")
  {
    Ok(only) -> {
      let only =
        string.split(only, ",")
        |> list.map(string.trim)
        |> list.filter(fn(field) { field != "" })
      list.filter(errors, fn(error) {
        list.any(only, fn(pattern) { field_matches(pattern, error.field) })
      })
    }
    Error(Nil) -> errors
  }
  let res = case errors {
    [] ->
      response.new(204)
      |> response.set_body(content.Empty)
      |> response.set_header("precognition-success", "true")
    errors -> {
      let messages =
        require_state("inertia.validate").config.messages(ctx.request)
      let by_field =
        list.fold(errors, [], fn(fields, error) {
          let message = problem.message(error.problem, messages)
          case list.key_find(fields, error.field) {
            Ok(previous) ->
              list.key_set(fields, error.field, [message, ..previous])
            Error(Nil) -> [#(error.field, [message]), ..fields]
          }
        })
        |> list.reverse
        |> list.map(fn(field) { #(field.0, list.reverse(field.1)) })
      let message = case by_field {
        [#(field, [first, ..]), ..] -> field <> " " <> first
        _ -> "The given data was invalid."
      }
      response.new(422)
      |> response.set_header("content-type", "application/json; charset=utf-8")
      |> response.set_body(content.Text(
        json.object([
          #("message", json.string(message)),
          #(
            "errors",
            json.object(
              list.map(by_field, fn(field) {
                #(field.0, json.array(field.1, json.string))
              }),
            ),
          ),
        ])
        |> json.to_string,
      ))
    }
  }
  res
  |> response.set_header("precognition", "true")
  |> response.set_header("vary", "Precognition")
}

/// Whether a field the form asks about, such as `items.*.name`, names
/// `field`, such as `items.0.name`.
fn field_matches(pattern: String, field: String) -> Bool {
  let segments = fn(path) { string.split(path, ".") }
  let pattern = segments(pattern)
  let field = segments(field)
  list.length(pattern) == list.length(field)
  && list.zip(pattern, field)
  |> list.all(fn(pair) { pair.0 == "*" || pair.0 == pair.1 })
}

fn put_errors(
  res: Response(Content),
  ctx: GuardedContext(guarded),
  state: State,
  errors: List(#(String, String)),
) -> Response(Content) {
  let flash = case state.config.flash {
    Some(flash) -> flash
    None ->
      panic as "howdy/inertia: errors need inertia.flash in the configuration to survive the redirect"
  }
  let bag = request.get_header(ctx.request, "x-inertia-error-bag")
  let stored =
    json.object([
      #("bag", case bag {
        Ok(bag) -> json.string(bag)
        Error(Nil) -> json.null()
      }),
      #(
        "errors",
        json.array(errors, fn(error) {
          json.preprocessed_array([json.string(error.0), json.string(error.1)])
        }),
      ),
    ])
    |> json.to_string
  flash.put(res, errors_flash(flash), flash.Danger, stored)
}

fn decode_errors(message: flash.Message) -> List(StoredError) {
  let decoder = {
    use bag <- decode.field("bag", decode.optional(decode.string))
    use errors <- decode.field(
      "errors",
      decode.list(decode.list(decode.string)),
    )
    decode.success(
      list.filter_map(errors, fn(pair) {
        case pair {
          [field, message] -> Ok(StoredError(bag:, field:, message:))
          _ -> Error(Nil)
        }
      }),
    )
  }
  json.parse(message.text, decoder) |> result.unwrap([])
}

fn errors_flash(flash: Flash) -> Flash {
  flash.cookie_name(flash, "howdy_inertia_errors")
}

// -- Helpers -----------------------------------------------------------------

fn is_inertia(req: Request(body)) -> Bool {
  request.get_header(req, "x-inertia") == Ok("true")
}

fn is_prefetch(req: Request(body)) -> Bool {
  request.get_header(req, "purpose") == Ok("prefetch")
}

fn list_header(req: Request(body), name: String) -> Result(List(String), Nil) {
  use value <- result.map(request.get_header(req, name))
  string.split(value, ",")
  |> list.map(string.trim)
  |> list.filter(fn(key) { key != "" })
}

fn url_of(req: Request(body)) -> String {
  case req.query {
    Some(query) -> req.path <> "?" <> query
    None -> req.path
  }
}

fn current_version(config: Inertia, assets: vite.Assets) -> String {
  case config.version {
    Some(version) -> version
    None -> vite.version(assets)
  }
}

fn require_state(caller: String) -> State {
  case get_state() {
    Ok(state) -> state
    Error(Nil) ->
      panic as {
        "howdy/inertia: "
        <> caller
        <> " needs inertia.middleware on the app or controller"
      }
  }
}

@external(erlang, "howdy_inertia_ffi", "now_ms")
fn now_ms() -> Int

@external(erlang, "howdy_inertia_ffi", "put_state")
fn put_state(state: State) -> Result(State, Nil)

@external(erlang, "howdy_inertia_ffi", "warn_at_most_every")
fn warn_at_most_every(key: String, interval_ms: Int) -> Bool

@external(erlang, "howdy_inertia_ffi", "mark_page")
fn mark_page() -> Nil

@external(erlang, "howdy_inertia_ffi", "take_page_mark")
fn take_page_mark() -> Bool

@external(erlang, "howdy_inertia_ffi", "get_state")
fn get_state() -> Result(State, Nil)

@external(erlang, "howdy_inertia_ffi", "restore_state")
fn restore_state(previous: Result(State, Nil)) -> Nil
