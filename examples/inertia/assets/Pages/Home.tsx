import { Deferred, Head, router } from '@inertiajs/react'
import { useState } from 'react'
import Layout from '../Layout'

type Props = {
  greeting: string
  server: { name: string; visits: number }
  stats?: { contacts: number }
}

export default function Home({ greeting, server, stats }: Props) {
  const [clicks, setClicks] = useState(0)
  return (
    <Layout title={greeting}>
      <Head title="Home" />
      <p>This page was rendered on the server, then React took it over in the browser.</p>
      <button id="clicks" onClick={() => setClicks(clicks + 1)}>
        Clicked {clicks} times
      </button>
      <p>
        <span id="server-name">{server.name}</span> has served this page{' '}
        <span id="visits">{server.visits}</span> times.{' '}
        <button id="recount" onClick={() => router.reload({ only: ['server.visits'] })}>
          Count again
        </button>
      </p>
      <Deferred data="stats" fallback={<p id="stats">Counting contacts…</p>}>
        <p id="stats">{stats?.contacts} contacts saved</p>
      </Deferred>
    </Layout>
  )
}
