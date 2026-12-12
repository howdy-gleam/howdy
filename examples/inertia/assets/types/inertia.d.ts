// Written by howdy/inertia/typed from the app's page declarations.
// Do not edit: change the declarations and write it again.

export type FlashMessage = {
  level: "info" | "success" | "danger"
  text: string
}

export type Contact = {
  name: string
  email: string
}

export type ContactsIndexProps = {
  contacts: Contact[]
}

export type SharedProps = {
  app: string
}

export type Pages = {
  "Contacts/Index": ContactsIndexProps
}

declare module '@inertiajs/core' {
  interface InertiaConfig {
    sharedPageProps: SharedProps
    flashDataType: { messages?: FlashMessage[] }
    errorValueType: string
  }
}
