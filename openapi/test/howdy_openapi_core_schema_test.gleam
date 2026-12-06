import gleam/json
import gleam/string
import howdy
import howdy/controller
import howdy/openapi
import howdy/openapi/endpoint
import howdy/openapi/schema as openapi_schema
import howdy/schema

// `howdy/openapi/schema` is `howdy/schema` from howdy itself, so schemas
// built with either work together and in endpoints.

fn point() -> schema.Schema(#(Int, Int)) {
  {
    use x <- schema.field("x", schema.int(), fn(point: #(Int, Int)) { point.0 })
    // A field described with the openapi module, inside a core schema.
    use y <- schema.field("y", openapi_schema.int(), fn(point: #(Int, Int)) {
      point.1
    })
    schema.success(#(x, y))
  }
  |> openapi_schema.named("Point")
}

pub fn core_and_openapi_schemas_mix_test() {
  let assert Ok(#(1, 2)) =
    json.parse("{\"x\":1,\"y\":2}", openapi_schema.decoder(point()))
  assert json.to_string(openapi_schema.to_json(#(3, 4), point()))
    == "{\"x\":3,\"y\":4}"

  let points =
    controller.new("point")
    |> endpoint.post("/", {
      use <- endpoint.describe([endpoint.response(200, "The point", point())])
      use body <- endpoint.body(point())
      use ctx <- endpoint.handle
      controller.json(ctx, schema.to_json(body, point()))
    })
  let document =
    openapi.document(
      openapi.new(title: "Points", version: "1.0.0"),
      howdy.new() |> howdy.controller(points),
    )
    |> json.to_string
  assert string.contains(
    document,
    "\"Point\":{\"type\":\"object\",\"properties\":{\"x\":{\"type\":\"integer\"},\"y\":{\"type\":\"integer\"}},\"required\":[\"x\",\"y\"]}",
  )
    as document
}
