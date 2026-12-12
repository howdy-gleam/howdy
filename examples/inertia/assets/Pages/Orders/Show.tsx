import { Head, router } from '@inertiajs/react'
import Layout from '../../Layout'

const statuses = ['placed', 'packed', 'shipped']

type Props = {
  id: string
  status: string
  you: string
  viewers: { name: string }[]
}

export default function Show({ id, status, you, viewers }: Props) {
  const set = (status: string) => router.post(`/orders/${id}/status`, { status }, { preserveScroll: true })
  return (
    <Layout title={`Order ${id}`}>
      <Head title={`Order ${id}`} />
      <p>
        Status: <output id="status">{status}</output>
      </p>
      <p>Open this page in two tabs: a change in one shows in the other.</p>
      {statuses.map((s) => (
        <button key={s} id={`set-${s}`} disabled={s === status} onClick={() => set(s)}>
          Mark {s}
        </button>
      ))}
      <p>
        Viewing now:{' '}
        <output id="viewers">
          {viewers.map((viewer) => (viewer.name === you ? `${viewer.name} (you)` : viewer.name)).join(', ')}
        </output>
      </p>
    </Layout>
  )
}
