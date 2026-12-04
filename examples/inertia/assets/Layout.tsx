import { Link, usePage } from '@inertiajs/react'
import type { ReactNode } from 'react'

type Flash = { messages?: { level: string; text: string }[] }

export default function Layout({ title, children }: { title: string; children: ReactNode }) {
  const { app } = usePage<{ app: string }>().props
  const flash = usePage().flash as Flash
  return (
    <>
      <nav>
        <strong>{app}</strong> <Link href="/">Home</Link> <Link href="/feed">Feed</Link>{' '}
        <Link href="/orders/1">Order</Link> <Link href="/contacts">Contacts</Link>{' '}
        <Link href="/nowhere">Broken link</Link>
      </nav>
      {flash?.messages?.map((m, i) => (
        <p key={i} className={`flash ${m.level}`} role="status">
          {m.text}
        </p>
      ))}
      <main>
        <h1>{title}</h1>
        {children}
      </main>
    </>
  )
}
