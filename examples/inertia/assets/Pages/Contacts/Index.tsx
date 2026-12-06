import { Head, Link } from '@inertiajs/react'
import Layout from '../../Layout'
import type { ContactsIndexProps } from '../../types/inertia'

// ContactsIndexProps is written from the page's declaration in
// src/howdy_inertia_example/pages.gleam.
export default function Index({ contacts }: ContactsIndexProps) {
  return (
    <Layout title="Contacts">
      <Head title="Contacts" />
      <ul id="contacts">
        {contacts.map((c, i) => (
          <li key={i}>
            {c.name} &lt;{c.email}&gt;
          </li>
        ))}
      </ul>
      <Link href="/contacts/new">New contact</Link>
    </Layout>
  )
}
