# howdy_inertia

[Inertia.js](https://inertiajs.com) pages for [howdy](https://github.com/howdy-gleam/howdy/blob/v1.0.1/README.md): build the frontend
in React, Vue or Svelte while routing, controllers and validation stay in
Gleam, the way Laravel apps do. There is no API to build and no client-side
router.

```sh
gleam add howdy_inertia@1
gleam run -m howdy/inertia/init react     # or vue, or svelte
npm install
```

`init` writes the Vite config, the entry file and a first page, using the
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

Deferred, optional, always and merge props, the equivalents of Laravel's
`Inertia::defer` and friends, go on a page builder:

```gleam
inertia.page("Dashboard")
|> inertia.prop("projects", projects_json)
|> inertia.defer("stats", fn() { stats_json(load_stats(db)) })
|> inertia.respond(ctx)
```

Once props (`once`, `share_once`), infinite scroll (`scroll`) and live
props over a howdy WebSocket (`live`, with `howdy/inertia/live`) work the
same way.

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
