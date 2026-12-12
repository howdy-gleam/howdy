//// Write the TypeScript for the typed pages:
////
//// ```sh
//// gleam run -m howdy_inertia_example/inertia_types             # write
//// gleam run -m howdy_inertia_example/inertia_types -- --check  # check, as CI does
//// ```

import howdy/inertia/typed
import howdy_inertia_example/pages

pub fn main() -> Nil {
  typed.write(
    "assets/types/inertia.d.ts",
    shared: pages.shared(),
    pages: pages.all(),
  )
}
