import gleam/http/response
import gleam/string
import howdy
import howdy/controller
import howdy/service
import howdy/testing
import howdy/welcome

pub fn page_is_a_complete_document_test() {
  let page = welcome.page()
  assert string.starts_with(page, "<!doctype html>")
  assert string.ends_with(page, "</html>\n")
}

pub fn page_loads_nothing_from_the_network_test() {
  let page = welcome.page()
  assert !string.contains(page, "<link rel='stylesheet'")
  assert !string.contains(page, "<script src")
  assert !string.contains(page, "@import")
}

pub fn handler_serves_the_page_from_a_route_test() {
  let app =
    howdy.new()
    |> howdy.controller(
      controller.new("") |> controller.get("/", welcome.handler),
    )
  let res = testing.get("/") |> testing.send(app)
  assert res.status == 200
  assert response.get_header(res, "content-type")
    == Ok("text/html; charset=utf-8")
  assert testing.text(res) == welcome.page()
}

pub fn handler_works_in_a_guarded_controller_test() {
  let app =
    howdy.new()
    |> howdy.controller(
      controller.guarded("", fn(_ctx) { Ok("guest") })
      |> controller.get("/", welcome.handler)
      |> controller.build,
    )
  assert { testing.get("/") |> testing.send(app) }.status == 200
}

pub fn an_app_with_no_routes_does_not_welcome_test() {
  assert { testing.get("/") |> testing.send(howdy.new()) }.status == 404
}

pub fn a_failing_guard_still_stops_the_page_test() {
  let app =
    howdy.new()
    |> howdy.controller(
      controller.guarded("", fn(_ctx) { Error(service.Unauthorized) })
      |> controller.get("/", welcome.handler)
      |> controller.build,
    )
  assert { testing.get("/") |> testing.send(app) }.status == 401
}
