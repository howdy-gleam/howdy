import { Head, useForm } from '@inertiajs/react'
import type { FormEvent } from 'react'
import Layout from '../../Layout'

export default function Create() {
  const form = useForm({ name: '', email: '' })
  const submit = (event: FormEvent) => {
    event.preventDefault()
    form.post('/contacts')
  }
  return (
    <Layout title="New contact">
      <Head title="New contact" />
      <form onSubmit={submit}>
        <label>
          Name <input id="name" value={form.data.name} onChange={(e) => form.setData('name', e.target.value)} />
        </label>
        {form.errors.name && <p id="name-error">{form.errors.name}</p>}
        <label>
          Email <input id="email" value={form.data.email} onChange={(e) => form.setData('email', e.target.value)} />
        </label>
        {form.errors.email && <p id="email-error">{form.errors.email}</p>}
        <button id="save" type="submit" disabled={form.processing}>
          Save
        </button>
      </form>
    </Layout>
  )
}
