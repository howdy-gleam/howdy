import { Deferred, Head } from '@inertiajs/react'
import { useState } from 'react'
import Layout from '../Layout'

type Props = { greeting: string; stats?: { contacts: number } }

export default function Home({ greeting, stats }: Props) {
  const [clicks, setClicks] = useState(0)
  return (
    <Layout title={greeting}>
      <Head title="Home" />
      <p>This page was rendered on the server, then React took it over in the browser.</p>
      <button id="clicks" onClick={() => setClicks(clicks + 1)}>
        Clicked {clicks} times
      </button>
      <Deferred data="stats" fallback={<p id="stats">Counting contacts…</p>}>
        <p id="stats">{stats?.contacts} contacts saved</p>
      </Deferred>
    </Layout>
  )
}
