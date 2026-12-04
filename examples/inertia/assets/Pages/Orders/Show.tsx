import { Head, router } from '@inertiajs/react'
import Layout from '../../Layout'

const statuses = ['placed', 'packed', 'shipped']

export default function Show({ id, status }: { id: string; status: string }) {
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
    </Layout>
  )
}
