//// The app's routes run without a server or a browser. The browser tests
//// in browser_test/ check the pages themselves.

import gleam/http/response
import gleam/json
import gleam/list
import gleam/string
import gleeunit
import howdy/testing
import howdy_inertia_example as example

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn first_visit_is_a_whole_page_test() {
  let res =
    testing.get("/contacts/new")
    |> testing.send(example.app(example.start_store()))
  assert res.status == 200
  let html = testing.text(res)
  // The server renderer, when it runs, writes the page with `/` escaped.
  assert string.contains(html, "\"component\":\"Contacts/Create\"")
    || string.contains(html, "\"component\":\"Contacts\\/Create\"")
}

pub fn invalid_contact_goes_back_with_errors_test() {
  let res =
    testing.post(
      "/contacts",
      json.object([#("name", json.string("")), #("email", json.string("x"))]),
    )
    |> testing.header("referer", "http://localhost/contacts/new")
    |> testing.send(example.app(example.start_store()))
  assert res.status == 302
  assert response.get_header(res, "location") == Ok("/contacts/new")
  assert testing.cookies(res)
    |> list.any(fn(cookie) { cookie.0 == "howdy_inertia_errors" })
}

pub fn valid_contact_is_saved_test() {
  let app = example.app(example.start_store())
  let res =
    testing.post(
      "/contacts",
      json.object([
        #("name", json.string("Ana")),
        #("email", json.string("ana@example.com")),
      ]),
    )
    |> testing.send(app)
  assert res.status == 302
  assert response.get_header(res, "location") == Ok("/contacts")
  let page = testing.get("/contacts") |> testing.send(app) |> testing.text
  assert string.contains(page, "ana@example.com")
}
