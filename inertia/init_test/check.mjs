// The page `init` writes, served by smoke.sh: rendered on the server, then
// hydrated in the browser.
import { equal, ok, run } from '../../ui/browser_test/harness.mjs'

const BASE = 'http://localhost:8799'

await run(
  {
    async 'the first page renders on the server and hydrates'(page) {
      const html = await (await fetch(`${BASE}/`)).text()
      ok(html.includes('data-server-rendered="true"'), 'server-rendered')
      ok(/<h1[^>]*>Howdy<\/h1>/.test(html), 'the heading, rendered')
      ok(/<title[^>]*>Home<\/title>/.test(html), 'the title, from the page')

      await page.goto('/')
      await page.click('button')
      await page.until(`document.querySelector('button').textContent.replace(/\\s+/g, ' ').trim() === 'Clicked 1 times'`)
      equal(await page.evaluate(`document.querySelectorAll('h1').length`), 1, 'one heading')
      equal(await page.evaluate('document.title'), 'Home', 'title')
    },
    async 'a missing page shows the error page'(page) {
      const res = await fetch(`${BASE}/nowhere`, { headers: { accept: 'text/html' } })
      equal(res.status, 404, 'status code')
      ok(/<h1[^>]*>Page not found<\/h1>/.test(await res.text()), 'rendered on the server')

      await page.goto('/nowhere')
      await page.until(`document.querySelector('h1')?.textContent === 'Page not found'`)
      equal(await page.evaluate('document.title'), 'Page not found', 'title')
    },
  },
  { base: BASE },
)
