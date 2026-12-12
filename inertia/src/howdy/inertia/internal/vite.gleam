//// The script and stylesheet tags for a Vite entry, from the dev server
//// while it runs and from the build manifest otherwise.

import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import logging
import simplifile

/// Where the assets come from for this request.
pub type Assets {
  /// `vite` is running; its URL, from the hot file.
  Dev(url: String)
  /// A build. `version` changes whenever the build does.
  Built(manifest: Manifest, version: String)
  /// Neither: no hot file and no manifest.
  Missing(manifest_path: String)
}

pub type Manifest =
  Dict(String, Chunk)

pub type Chunk {
  Chunk(file: String, css: List(String), imports: List(String))
}

pub type Config {
  Config(
    entry: String,
    react: Bool,
    build_directory: String,
    build_url: String,
    hot_file: String,
  )
}

/// The assets as they are now. The hot file is checked on every call, so
/// starting or stopping `vite` takes effect without a restart. A manifest is
/// parsed once per build and then kept.
pub fn assets(config: Config) -> Assets {
  case simplifile.read(config.hot_file) {
    Ok(url) -> Dev(url: trim_slash(string.trim(url)))
    Error(_) -> built(manifest_path(config))
  }
}

pub fn version(assets: Assets) -> String {
  case assets {
    Built(version:, ..) -> version
    Dev(..) | Missing(..) -> ""
  }
}

pub fn manifest_path(config: Config) -> String {
  config.build_directory <> "/.vite/manifest.json"
}

type Cached {
  Cached(version: String, manifest: Manifest)
}

/// The manifest is read on each call, as a rebuild can keep its size and
/// modification second, but parsed only when its hash changes.
fn built(path: String) -> Assets {
  case simplifile.read_bits(path) {
    Error(_) -> Missing(manifest_path: path)
    Ok(bits) -> {
      let version = md5_hex(bits)
      case cached(path) {
        Ok(Cached(version: cached_version, manifest:))
          if cached_version == version
        -> Built(manifest:, version:)
        _ ->
          case parse(bits) {
            Ok(manifest) -> {
              cache(path, Cached(version:, manifest:))
              Built(manifest:, version:)
            }
            Error(reason) -> {
              logging.log(
                logging.Error,
                "howdy/inertia: cannot read the Vite manifest at "
                  <> path
                  <> ": "
                  <> reason,
              )
              Missing(manifest_path: path)
            }
          }
      }
    }
  }
}

fn parse(bits: BitArray) -> Result(Manifest, String) {
  use text <- result.try(
    bit_array.to_string(bits) |> result.replace_error("not UTF-8"),
  )
  json.parse(text, decode.dict(decode.string, chunk_decoder()))
  |> result.replace_error("not a Vite manifest")
}

fn chunk_decoder() -> decode.Decoder(Chunk) {
  use file <- decode.field("file", decode.string)
  use css <- decode.optional_field("css", [], decode.list(decode.string))
  use imports <- decode.optional_field(
    "imports",
    [],
    decode.list(decode.string),
  )
  decode.success(Chunk(file:, css:, imports:))
}

/// The tags that load the entry, for the document head.
pub fn tags(config: Config, assets: Assets) -> String {
  case assets {
    Dev(url:) ->
      [
        script(url <> "/@vite/client"),
        case config.react {
          True -> react_refresh(url)
          False -> ""
        },
        script(url <> "/" <> config.entry),
      ]
      |> list.filter(fn(tag) { tag != "" })
      |> string.join("\n")
    Built(manifest:, ..) -> built_tags(config, manifest)
    Missing(manifest_path:) -> {
      logging.log(
        logging.Warning,
        "howdy/inertia: no Vite dev server (no "
          <> config.hot_file
          <> ") and no build manifest at "
          <> manifest_path
          <> "; run `npx vite` or `npx vite build`",
      )
      "<!-- howdy/inertia: no Vite dev server or build manifest -->"
    }
  }
}

fn built_tags(config: Config, manifest: Manifest) -> String {
  case dict.get(manifest, config.entry) {
    Error(Nil) -> {
      logging.log(
        logging.Error,
        "howdy/inertia: the Vite manifest has no entry " <> config.entry,
      )
      "<!-- howdy/inertia: the Vite manifest has no entry -->"
    }
    Ok(entry) -> {
      let imported = imports(manifest, entry.imports)
      let css =
        list.flat_map([entry, ..imported], fn(chunk) { chunk.css })
        |> list.unique
      let url = fn(file) { config.build_url <> "/" <> file }
      list.flatten([
        list.map(css, fn(file) {
          "<link rel=\"stylesheet\" href=\"" <> attribute(url(file)) <> "\">"
        }),
        list.map(imported, fn(chunk) {
          "<link rel=\"modulepreload\" href=\""
          <> attribute(url(chunk.file))
          <> "\">"
        }),
        [script(url(entry.file))],
      ])
      |> string.join("\n")
    }
  }
}

/// Every chunk the entry imports, directly or not, each once, in the order
/// they are first reached.
fn imports(manifest: Manifest, keys: List(String)) -> List(Chunk) {
  let #(_, found) = visit(manifest, keys, #([], []))
  list.reverse(found)
}

fn visit(
  manifest: Manifest,
  keys: List(String),
  acc: #(List(String), List(Chunk)),
) -> #(List(String), List(Chunk)) {
  use #(seen, found), key <- list.fold(keys, acc)
  case list.contains(seen, key), dict.get(manifest, key) {
    False, Ok(chunk) ->
      visit(manifest, chunk.imports, #([key, ..seen], [chunk, ..found]))
    _, _ -> #(seen, found)
  }
}

fn script(src: String) -> String {
  "<script type=\"module\" src=\"" <> attribute(src) <> "\"></script>"
}

/// The preamble `@vitejs/plugin-react` needs before any component loads,
/// which an HTML page not served by Vite has to include itself.
fn react_refresh(url: String) -> String {
  "<script type=\"module\">
import RefreshRuntime from \"" <> url <> "/@react-refresh\"
RefreshRuntime.injectIntoGlobalHook(window)
window.$RefreshReg$ = () => {}
window.$RefreshSig$ = () => (type) => type
window.__vite_plugin_react_preamble_installed__ = true
</script>"
}

/// Escape text for an HTML attribute or element.
pub fn attribute(text: String) -> String {
  text
  |> string.replace("&", "&amp;")
  |> string.replace("\"", "&quot;")
  |> string.replace("<", "&lt;")
  |> string.replace(">", "&gt;")
}

pub fn trim_slash(url: String) -> String {
  case string.ends_with(url, "/") {
    True -> string.drop_end(url, 1)
    False -> url
  }
}

@external(erlang, "howdy_inertia_ffi", "cached")
fn cached(key: String) -> Result(Cached, Nil)

@external(erlang, "howdy_inertia_ffi", "cache")
fn cache(key: String, value: Cached) -> Nil

@external(erlang, "howdy_inertia_ffi", "md5_hex")
fn md5_hex(bits: BitArray) -> String
