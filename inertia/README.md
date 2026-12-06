# howdy_inertia

[Inertia.js](https://inertiajs.com) pages for [howdy](https://github.com/howdy-gleam/howdy/blob/v1.0.1/README.md): build the frontend
in React, Vue or Svelte while routing, controllers and validation stay in
Gleam, the way Laravel apps do. There is no API to build and no client-side
router.

```sh
gleam add howdy_inertia@1
gleam run -m howdy/inertia/init react     # or vue, or svelte; add --typed for typed props
npm install
```

`init` writes the Vite config, the entry file, a first page and an error page, using the
Vite plugin and live props transport from the
[`@howdy/inertia`](https://github.com/howdy-gleam/howdy/blob/v1.0.1/inertia/npm/README.md) npm package.

## Set it up once

```gleam
import howdy/inertia

let pages =
  inertia.new(inertia.React, entry: "assets/app.tsx")
  |> inertia.title("Acme")
  |> inertia.flash(app_flash)
  |> inertia.share(fn(ctx) { [#("auth", current_user_json(ctx))] })

howdy.new()
|> howdy.middleware(inertia.middleware(pages))
|> howdy.controller(static.serve(at: "/build", from: "priv/static/build"))
|> howdy.controller(users())
```

## Render a page

```gleam
controller.get("/users/:id", fn(ctx) {
  inertia.render(ctx, "Users/Show", [#("user", user_json(user))])
})
```

Deferred, optional and always props, the equivalents of Laravel's
`Inertia::defer` and friends, go on a page builder. Modifiers named by
the prop's key then say how the browser combines it: `merge`, `prepend`,
`deep_merge` and `match_on`, `once`, infinite `scroll`, and `live` over a
howdy WebSocket, with presence channels that list who is on a page.

```gleam
inertia.page("Dashboard")
|> inertia.prop("projects", projects_json)
|> inertia.defer("activity", fn() { activity_json(load_activity(db)) })
|> inertia.merge("activity")
|> inertia.match_on("activity", "id")
|> inertia.respond(ctx)
```

`howdy/inertia/typed` declares props with `howdy/schema` schemas instead,
when you want them: the compiler checks what a controller sends, and the
pages get TypeScript types written from the same declarations.

## Forms

```gleam
controller.post("/users", fn(ctx) {
  use input <- body.json(ctx, new_user_decoder())
  use user <- inertia.validate(ctx, validate_user(input))
  create_user(db, user)
  inertia.redirect(ctx, to: "/users")
  |> flash.put(app_flash, flash.Success, "User created")
})
```

The page the browser returns to gets the errors as its `errors` prop,
which `useForm` shows, and the flash messages as Inertia flash data. The
same handler validates fields as they are filled in, for
`useForm('post', '/users', ...)` and `form.validate('email')`, the way
Laravel's Precognition does.

`inertia.error_page("Error")` shows a page component of the app's own when
a visit fails with a `404`, a `500` or another error, in place of the
response in a modal.

The middleware handles the rest of the protocol: asset version checks,
`303` redirects after `PUT`, `PATCH` and `DELETE`, and `Vary: X-Inertia`.
It targets the Inertia v3 client.

## Testing

`howdy/inertia/testing` reads the page a response renders, as Laravel's
`assertInertia` does:

```gleam
let page = testing.get("/users/1") |> testing.send(app) |> inertia_testing.page

assert page.component == "Users/Show"
assert inertia_testing.prop(page, "user.name", decode.string) == Ok("Ann")
```

## Server-side rendering

```gleam
inertia.new(inertia.React, entry: "assets/app.tsx") |> inertia.ssr
```

While `vite` runs, it renders pages in development. For a release, run
the renderer built by `vite build --ssr` next to the app. If it can't
render a page, the page is rendered in the browser instead.

See the [guide](https://github.com/howdy-gleam/howdy/blob/v1.0.1/docs/inertia/overview.djot) for the Vite setup, the
entry file and running the renderer.
