import { Head, Link } from '@inertiajs/react'
import Layout from '../../Layout'

type Contact = { name: string; email: string }

export default function Index({ contacts }: { contacts: Contact[] }) {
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
