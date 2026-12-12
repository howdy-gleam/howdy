import { Head, InfiniteScroll } from '@inertiajs/react'
import Layout from '../Layout'

type Post = { id: number; title: string }

export default function Feed({ posts }: { posts: { data: Post[] } }) {
  return (
    <Layout title="Feed">
      <Head title="Feed" />
      <InfiniteScroll data="posts" loading={<p>Loading more…</p>}>
        {posts.data.map((post) => (
          <article key={post.id} className="post" style={{ minHeight: 80 }}>
            {post.title}
          </article>
        ))}
      </InfiniteScroll>
    </Layout>
  )
}
