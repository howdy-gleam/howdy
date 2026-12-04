import { Head } from '@inertiajs/react'
import Layout from '../Layout'

const titles: Record<number, string> = {
  403: 'Not allowed',
  404: 'Page not found',
  429: 'Too many requests',
  500: 'Something went wrong',
  503: 'Back soon',
}

// Shown by inertia.error_page in place of a failed page.
export default function Error({ status }: { status: number }) {
  const title = titles[status] ?? 'Something went wrong'
  return (
    <Layout title={title}>
      <Head title={title} />
      <p id="status">Error {status}</p>
    </Layout>
  )
}
