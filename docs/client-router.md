# Client router

**Status:** groundwork only, switched off. Nothing that ships imports it, and
`react/router/switchedOff.test.js` fails if something does.
**Last verified:** 2026-12-26

Today every link is a page load: the server builds the whole page, and the browser throws the old one
away. The client router fetches the next page's data from `/api/pagestate` instead and draws it in place.
This is step 7 of the [roadmap](DEVELOPER-ROADMAP.md); the data side is described in
[pagestate-design.md](pagestate-design.md).

## The parts

| File | What it does |
|---|---|
| `react/router/address.js` | `resolveAddress(href)`: what an address means and where its data is. `nodeAddress(node)`: a node's own address |
| `react/router/navigator.js` | `createNavigator({ showPage })`: links, back/forward, scroll position, and falling back to a page load |
| `react/hooks/useDocumentMeta.js` | Sets the title, canonical address, description, robots, link preview tags and structured data from the page's `meta` |
| `tests/fixtures/addresses.json` | Addresses and what each one means, for both languages |
| `tests/fixtures/page-meta.json` | The metadata and the `<head>` the server makes for four pages |

**One rule holds it together: when in doubt, load the page.** `resolveAddress` gives `api: null` for
anything only the server can answer, and the navigator turns every refusal and error into an ordinary
page load. A gap costs speed, not correctness.

### Which addresses stay page loads

- Anything that isn't `/`, `/index.pl`, `/title/…`, `/e2node/…`, `/node/…`, `/user/…` or `/s/…` on this
  site: `/api`, static files, the sitemap, other sites. Clicks with a modifier key, new tabs, downloads.
- The front page. Guests and members get different ones, and `/api/pagestate` with no node only knows the
  members' one.
- Short links (`/s/…`), which only redirect, and feeds and other whole documents (types `ticker`,
  `fullpage`, `jsonexport`).
- Titles of types where several nodes can share one (`writeup`, `draft`, `setting`, …). The page shows a
  choice; the API would pick one. This includes **every writeup's own address**,
  `/user/<author>/writeups/<title>`: the API can't look up by author.
- `?displaytype=` other than `display`, and `?op`, `?lastnode_id`, `?match_all`, `?soundex`,
  `?should_redirect`, which the server acts on before it shows anything.
- Addresses with codes that aren't UTF-8 (`/title/caf%E9`).
- A link followed from an e2node or a writeup by a member, because the page load makes the softlink.

An address encoded twice (`/title/Who%253F`) goes to the API like any other. It finds nothing there, so the
page is loaded and the server redirects to the right address.

### Keeping Perl and JavaScript the same

The rules live in three places: `Everything::HTML` (reading), `Everything::Application::canonical_path`
(writing) and `address.js` (both). `LinkNode.js` writes its own, slightly different, form.
`tests/fixtures/addresses.json` has one line per address:

- `react/router/address.test.js` checks the JavaScript and what `LinkNode` renders.
- `t/440_client_router_addresses.t` checks the server's real functions, that each page and its
  `/api/pagestate` answer are the same node, and that awkward titles really open.
- `t/441_client_router_meta.t` and `useDocumentMeta.test.js` do the same for the `<head>`: after moving
  from page A to page B, the tags are the ones the server would have sent for B.

To change how an address is read, change the fixture first; both tests then say what's left.

### Known differences

`misses` in the fixture lists titles whose link doesn't lead to them. These are bugs in the pages as they
are today, not in the router, which reads the addresses as the server does:

| Title | What happens |
|---|---|
| Stored with `&#91;`, `&#93;`, `&lt;`, `&gt;` or `&#124;` | `LinkNode` links to the decoded title, and the server drops those characters from titles |
| `0` | The server takes it for no title and shows the front page. `NodeBase::genWhereString` would leave the title out of the query, too |
| `.` or `..` | Browsers take it for a folder. Only `/node/<id>` can work |

Differences that don't matter: `LinkNode` writes a space as `%20` where the server writes `+`, and leaves
more punctuation as it is. `nodeAddress` can't tell the two front pages, whose own address is `/`.

Titles stored with other entities (`&#32654;`, `M&uuml;ller`) are marked `serverFinds`: links use the
characters, and `Everything::HTML` looks for the stored form when nothing has the title as it is. The API
doesn't, so those links are page loads.

## Switching it on

### First

1. **Writeups by author.** Give `/api/pagestate` an `author` parameter that follows
   `handleUserRequest` (the writeup in that e2node, else the draft, else the start of the title), then
   drop that case from `apiFor` in `address.js`. Without it, writeup links are all page loads.
2. **Softlinks.** `Everything::HTML::gotoNode` makes them, from the `lastnode_id` cookie or parameter;
   `/api/pagestate` doesn't. Until it does (or a small POST does), members' links from e2nodes stay page
   loads: `softlinkWaiting` in `navigator.js`.
3. **Links with `?lastnode_id=0`** (header, nodelets) mean "no softlink". The cookie made that the default,
   so the parameter can go; as long as it's there, those links are page loads.
4. **The front page.** Have `/api/pagestate` use `default_guest_node` for guests, as
   `handleUserRequest` does, then let `apiFor` answer for it.
5. **The daily votes.** `mod_perlInit` calls `refreshVotesAndCools`; API requests don't. A tab that never
   loads a page would never get the day's votes and C!s.
6. **Full reloads (#4586).** They keep working, but each throws away what the router saved. The
   ones left in `react/` need local updates instead.
7. **Pages that read the address on the server.** Done (2026-12-27): only the feeds, short links and the
   three search pages still do. Their parameters are passed on to `/api/pagestate`, so the search pages work.
8. **The CSRF guard (#4301).** The router only makes GET requests, so it neither needs the guard nor gets in its
   way. Land it first anyway: more of the site then runs from one long-lived page.

**#4129** is not a blocker. The rewrite rules it wants gone are already out of `apache2.conf.erb`. What's
left is Perl reading the address (`_route_params_from_path`), which first page loads need either way. If
it moves, `t/440` has to call it at its new place.

### Then

1. In `react/utils/urlParams.js`, have `pushParams` and `replaceParams` pass `window.history.state` on
   instead of `{}`, and the same in `Documents/Settings.js`. The navigator then knows the entry belongs to the
   page on screen. Without this, going back over a parameter change fetches the page again.
2. In `react/index.js`, render this instead of `<PageLayout e2={e2} />`:

   ```jsx
   const App = ({ firstPage }) => {
     const [{ page, visit }, setShown] = useState({ page: firstPage, visit: 0 })
     useDocumentMeta(page.meta)                   // the first page has none: the server sent its head
     useEffect(() => createNavigator({
       showPage: (next) => {
         window.e2 = next                         // about 20 components read it
         const type = next.node?.type || ''       // as Everything::Controller::layout does
         document.body.className = ['e2node', 'writeup', 'draft'].includes(type) ? `writeuppage ${type}` : type
         clearLastNodeCookie()
         flushSync(() => setShown((shown) => ({ page: next, visit: shown.visit + 1 })))
       }
     }).start(), [])
     return <PageLayout key={visit} e2={page} />
   }
   ```

   `key` starts every page afresh, which is what components expect today. Keeping the header and nodelets
   between pages is a later step: they copy `e2` into state when they start.
3. `setupSoftlinkTracking(e2.softlink_from)` remembers the first page. Read `window.e2` at the click instead.
4. Google Analytics counts a page view when the page loads. Send one from `showPage`, and check that GA's
   own "history events" setting isn't also counting. Guests see ads that are fetched per page load, so
   start with members only.
5. Move the focus to the new page's heading, so screen readers notice the change.
6. Delete `react/router/switchedOff.test.js`, and prove it with a recorded browser run (the `e2e-demo`
   skill): links, back and forward, scroll position, signing out, a page that needs signing in.

The code in step 2 was tried in Chromium on 2026-12-26 with a throwaway build, as a guest and as a
member: pages changed without a reload, back returned to the same scroll position, and title, body class
and head tags were the same as after a page load.

To roll out gradually, only call `start()` for some members (a setting, or admins first). To switch it off
again, don't call it.
