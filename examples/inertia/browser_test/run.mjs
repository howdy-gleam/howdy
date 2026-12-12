// Browser tests for the Inertia example, with the harness from
// ui/browser_test. They run against a production build, with the server
// renderer running:
//
//   npm ci && npm run build
//   npm run ssr &                                # the renderer, on :13714
//   gleam run &                                  # the app, on :8794
//   node browser_test/run.mjs [filter]
//
// BASE_URL and CHROMIUM override the defaults. Needs Node 22+.

import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { setTimeout as sleep } from 'node:timers/promises';
import { equal, ok, run } from '../../../ui/browser_test/harness.mjs';

const BASE = process.env.BASE_URL || 'http://localhost:8794';
const MANIFEST = fileURLToPath(new URL('../priv/static/build/.vite/manifest.json', import.meta.url));

const text = (selector) => `document.querySelector(${JSON.stringify(selector)})?.textContent`;
const posts = `document.querySelectorAll('.post').length`;

// Set an order's status as another visitor would, from outside the page.
const setStatus = (status) =>
  fetch(`${BASE}/orders/1/status`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', referer: `${BASE}/orders/1` },
    body: JSON.stringify({ status }),
    redirect: 'manual',
  });

await run(
  {
    async 'the server renders the page and React hydrates it'(page) {
      const html = await (await fetch(`${BASE}/`)).text();
      ok(html.includes('data-server-rendered="true"'), 'server-rendered markup');
      ok(html.includes('<title data-inertia="">Home</title>'), 'the title from <Head>');
      ok(html.includes('Clicked <!-- -->0<!-- --> times'), 'the button, rendered');

      await page.goto('/');
      // A hydration mismatch throws, which fails the test.
      await page.click('#clicks');
      await page.until(`${text('#clicks')} === 'Clicked 1 times'`);
      // The deferred prop arrives after the page.
      await page.until(`${text('#stats')}.endsWith('contacts saved')`);
    },

    async 'a reload of a nested prop changes just that part'(page) {
      await page.goto('/')
      await page.evaluate('window.marker = 1')
      const before = Number(await page.evaluate(text('#visits')))
      await page.click('#recount')
      await page.until(`Number(${text('#visits')}) > ${before}`)
      equal(await page.evaluate(text('#server-name')), 'howdy', 'the rest of the prop is kept')
      equal(await page.evaluate('window.marker'), 1, 'without reloading')
    },

    async 'links visit pages without reloading'(page) {
      await page.goto('/');
      await page.evaluate('window.marker = 1');
      await page.click('a[href="/contacts"]');
      await page.until(`location.pathname === '/contacts' && ${text('h1')} === 'Contacts'`);
      equal(await page.evaluate('window.marker'), 1, 'the same document');
      equal(await page.evaluate('document.title'), 'Contacts', 'title');
      await page.evaluate('history.back()');
      await page.until(`location.pathname === '/' && ${text('h1')} === 'Howdy from Gleam'`);
    },

    async 'the feed loads more posts as it scrolls'(page) {
      await page.goto('/feed');
      equal(await page.evaluate(posts), 20, 'the first page');
      await page.evaluate('window.scrollTo(0, document.body.scrollHeight)');
      await page.until(`${posts} === 40`, 5000);
      await page.evaluate('window.scrollTo(0, document.body.scrollHeight)');
      await page.until(`${posts} === 45`, 5000);
      const titles = await page.evaluate(`[...document.querySelectorAll('.post')].map((p) => p.textContent)`);
      equal(titles, Array.from({ length: 45 }, (_, i) => `Post ${i + 1}`), 'every post once, in order');
      // Nothing more to load.
      await page.evaluate('window.scrollTo(0, document.body.scrollHeight)');
      await sleep(500);
      equal(await page.evaluate(posts), 45, 'still 45');
    },

    async 'a form shows its errors, then saves with a flash message'(page) {
      await page.goto('/contacts/new');
      await page.click('#save');
      await page.until(`${text('#name-error')} === 'must not be empty'`);
      ok((await page.evaluate(text('#email-error'))).includes('email'), 'an email error');

      await page.focus('#name');
      await page.type('Ana');
      await page.focus('#email');
      await page.type('ana@example.com');
      await page.click('#save');
      await page.until(`location.pathname === '/contacts'`);
      await page.until(`${text('.flash')} === 'Saved Ana'`);
      ok((await page.evaluate(text('#contacts'))).includes('Ana <ana@example.com>'), 'listed');

      // The flash message is shown once.
      await page.goto('/contacts');
      equal(await page.evaluate(`document.querySelector('.flash')`), null, 'no flash after a reload');
    },

    async 'a form checks each field on the server as it is filled in'(page) {
      const before = await (await fetch(`${BASE}/contacts`)).text()
      await page.goto('/contacts/new')
      await page.focus('#email')
      await page.type('not an email')
      // Leaving the field asks the server, without submitting.
      await page.focus('#name')
      await page.until(`${text('#email-error')} === 'must be a valid email address'`)
      equal(await page.evaluate(text('#name-error')), undefined, 'no error for a field not yet left')
      equal(await page.evaluate('location.pathname'), '/contacts/new', 'still on the form')

      await page.focus('#email')
      await page.evaluate(`document.querySelector('#email').select()`)
      await page.type('bo@example.com')
      await page.focus('#name')
      await page.until(`${text('#email-ok')} === 'Looks good' && !document.querySelector('#email-error')`)

      // Checking saved nothing.
      equal(await (await fetch(`${BASE}/contacts`)).text(), before, 'no contact saved')
    },

    async 'an order shows status changes made elsewhere, live'(page) {
      await setStatus('placed');
      await page.goto('/orders/1');
      equal(await page.evaluate(text('#status')), 'placed', 'status');
      await page.evaluate('window.marker = 1');
      // Let the socket connect and subscribe.
      await sleep(500);

      await setStatus('shipped');
      await page.until(`${text('#status')} === 'shipped'`, 5000);
      equal(await page.evaluate('window.marker'), 1, 'without reloading');

      // A change made on the page itself shows too.
      await page.click('#set-packed');
      await page.until(`${text('#status')} === 'packed'`);
      equal(await page.evaluate('window.marker'), 1, 'still without reloading');
    },

    async 'an order shows who else is viewing it'(page) {
      await page.goto('/orders/2');
      await page.until(`/^Guest \\d+ \\(you\\)$/.test(${text('#viewers')})`, 5000);

      // Someone else opens the order, from outside the page.
      const other = new WebSocket(`${BASE.replace('http', 'ws')}/inertia/live`);
      await new Promise((resolve, reject) => {
        other.onmessage = ({ data }) => {
          if (JSON.parse(data).type === 'connected') resolve();
        };
        other.onerror = reject;
      });
      other.send(JSON.stringify({ type: 'subscribe', channel: { name: 'orders.2', type: 'presence' } }));
      await page.until(`${text('#viewers')}.split(', ').length === 2`, 5000);
      ok((await page.evaluate(text('#viewers'))).includes('(you)'), 'still listed');

      // And leaves.
      other.close();
      await page.until(`${text('#viewers')}.split(', ').length === 1`, 5000);
    },

    async 'a broken link shows the error page'(page) {
      await page.goto('/')
      await page.evaluate('window.marker = 1')
      await page.click('a[href="/nowhere"]')
      await page.until(`location.pathname === '/nowhere' && ${text('h1')} === 'Page not found'`)
      equal(await page.evaluate(text('#status')), 'Error 404', 'status')
      equal(await page.evaluate('window.marker'), 1, 'shown in place, not in a modal or a new document')
      equal(await page.evaluate(`document.querySelector('iframe, dialog')`), null, 'no modal')

      // Loading it directly shows the same page, rendered on the server.
      const res = await fetch(`${BASE}/nowhere`, { headers: { accept: 'text/html' } })
      equal(res.status, 404, 'status code')
      ok((await res.text()).includes('Page not found'), 'server-rendered error page')
    },

    async 'new assets reload the page on the next visit'(page) {
      const manifest = readFileSync(MANIFEST, 'utf8');
      try {
        await page.goto('/');
        await page.evaluate('window.marker = 1');
        // A deploy: the manifest, and so the asset version, changes.
        writeFileSync(MANIFEST, manifest + '\n');
        await page.click('a[href="/feed"]');
        await page.until(`location.pathname === '/feed' && window.marker === undefined && ${posts} >= 20`, 5000);
      } finally {
        writeFileSync(MANIFEST, manifest);
      }
    },
  },
  { base: BASE },
);
