//// Typed props: the contacts list and the prop every page shares are
//// declared here with schemas. Controllers send them with
//// `howdy/inertia/typed`, and `inertia_types` writes their TypeScript to
//// `assets/types/inertia.d.ts`, which the React pages import.

import howdy/inertia/typed
import howdy/schema.{type Schema}

pub type Contact {
  Contact(name: String, email: String)
}

pub fn contact() -> Schema(Contact) {
  {
    use name <- schema.field("name", schema.string(), fn(contact: Contact) {
      contact.name
    })
    use email <- schema.field("email", schema.string(), fn(contact: Contact) {
      contact.email
    })
    schema.success(Contact(name:, email:))
  }
  |> schema.named("Contact")
}

/// The app's name, which every page gets.
pub fn app_name() -> typed.Prop(String, typed.Sent) {
  typed.prop("app", schema.string())
}

pub fn contacts() -> typed.Prop(List(Contact), typed.Sent) {
  typed.prop("contacts", schema.list(contact()))
}

pub fn contacts_index() -> typed.Page {
  typed.page("Contacts/Index", [typed.declare(contacts())])
}

/// Every typed page, for `inertia_types`.
pub fn all() -> List(typed.Page) {
  [contacts_index()]
}

/// Every typed shared prop, for `inertia_types`.
pub fn shared() -> List(typed.Declared) {
  [typed.declare(app_name())]
}
