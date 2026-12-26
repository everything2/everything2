import {
  escapeHtml,
  stripHtml,
  decodeHtmlEntities,
  parseLinkContent,
  parseLinks,
  parseLinksToHtml,
  LINK_TYPE
} from './linkParser'

describe('linkParser', () => {
  describe('escapeHtml', () => {
    it('escapes ampersands', () => {
      expect(escapeHtml('Tom & Jerry')).toBe('Tom &amp; Jerry')
    })

    it('escapes angle brackets', () => {
      expect(escapeHtml('<script>')).toBe('&lt;script&gt;')
    })

    it('escapes quotes', () => {
      expect(escapeHtml('He said "hello"')).toBe('He said &quot;hello&quot;')
    })

    it('escapes single quotes', () => {
      expect(escapeHtml("It's fine")).toBe("It&#039;s fine")
    })

    it('handles empty string', () => {
      expect(escapeHtml('')).toBe('')
    })

    it('handles null/undefined', () => {
      expect(escapeHtml(null)).toBe('')
      expect(escapeHtml(undefined)).toBe('')
    })
  })

  describe('stripHtml', () => {
    it('removes simple tags', () => {
      expect(stripHtml('<b>bold</b>')).toBe('bold')
    })

    it('removes tags with attributes', () => {
      expect(stripHtml('<a href="test">link</a>')).toBe('link')
    })

    it('removes nested tags', () => {
      expect(stripHtml('<div><span>text</span></div>')).toBe('text')
    })

    it('handles empty string', () => {
      expect(stripHtml('')).toBe('')
    })
  })

  describe('decodeHtmlEntities', () => {
    it('decodes the common entities', () => {
      expect(decodeHtmlEntities('&lt;b&gt; &amp; &quot;q&quot; &#39;s&#039;')).toBe('<b> & "q" \'s\'')
    })

    it('decodes each entity once, so an escaped entity stays literal text', () => {
      expect(decodeHtmlEntities('&amp;lt;b&amp;gt;')).toBe('&lt;b&gt;')
      expect(decodeHtmlEntities('&amp;amp;')).toBe('&amp;')
    })

    it('leaves bracket entities alone', () => {
      expect(decodeHtmlEntities('&#91;x&#93;')).toBe('&#91;x&#93;')
    })

    it('keeps a literal entity in a link title as text', () => {
      // "&amp;lt;" is a user's literal "&lt;"; decoding twice would turn it into "<"
      // and stripHtml would then eat the rest of the title.
      const [segment] = parseLinks('[a &amp;lt;b&amp;gt; c]')
      expect(segment.title).toBe('a &lt;b&gt; c')
    })
  })

  describe('parseLinkContent - External links', () => {
    it('parses simple https URL', () => {
      const result = parseLinkContent('https://reddit.com', '[https://reddit.com]')
      expect(result).toEqual({
        type: LINK_TYPE.EXTERNAL,
        url: 'https://reddit.com',
        display: 'https://reddit.com',
        href: 'https://reddit.com'
      })
    })

    it('parses simple http URL', () => {
      const result = parseLinkContent('http://example.com', '[http://example.com]')
      expect(result).toEqual({
        type: LINK_TYPE.EXTERNAL,
        url: 'http://example.com',
        display: 'http://example.com',
        href: 'http://example.com'
      })
    })

    it('parses URL with custom display text', () => {
      const result = parseLinkContent('https://reddit.com|Reddit', '[https://reddit.com|Reddit]')
      expect(result).toEqual({
        type: LINK_TYPE.EXTERNAL,
        url: 'https://reddit.com',
        display: 'Reddit',
        href: 'https://reddit.com'
      })
    })

    it('parses URL with empty pipe (uses [link])', () => {
      const result = parseLinkContent('https://reddit.com|', '[https://reddit.com|]')
      expect(result).toEqual({
        type: LINK_TYPE.EXTERNAL,
        url: 'https://reddit.com',
        display: '[link]',
        href: 'https://reddit.com'
      })
    })

    it('parses URL with query string', () => {
      const result = parseLinkContent('https://example.com/path?query=1&foo=bar', '[https://example.com/path?query=1&foo=bar]')
      expect(result.type).toBe(LINK_TYPE.EXTERNAL)
      expect(result.url).toBe('https://example.com/path?query=1&foo=bar')
    })

    it('parses URL with fragment', () => {
      const result = parseLinkContent('https://example.com/page#section', '[https://example.com/page#section]')
      expect(result.type).toBe(LINK_TYPE.EXTERNAL)
      expect(result.url).toBe('https://example.com/page#section')
    })

    it('handles whitespace around URL', () => {
      const result = parseLinkContent('  https://reddit.com  ', '[  https://reddit.com  ]')
      expect(result.url).toBe('https://reddit.com')
    })
  })

  describe('parseLinkContent - Internal links', () => {
    it('parses simple node title', () => {
      const result = parseLinkContent('node title', '[node title]')
      expect(result).toEqual({
        type: LINK_TYPE.INTERNAL,
        title: 'node title',
        display: 'node title',
        href: '/title/node%20title'
      })
    })

    it('parses pipelink with display text', () => {
      const result = parseLinkContent('actual title|shown text', '[actual title|shown text]')
      expect(result).toEqual({
        type: LINK_TYPE.INTERNAL,
        title: 'actual title',
        display: 'shown text',
        href: '/title/actual%20title'
      })
    })

    it('strips HTML from title for URL', () => {
      const result = parseLinkContent('<b>formatted</b> title', '[<b>formatted</b> title]')
      expect(result.title).toBe('formatted title')
      expect(result.href).toBe('/title/formatted%20title')
    })

    it('handles special characters in title', () => {
      const result = parseLinkContent('Tom & Jerry', '[Tom & Jerry]')
      expect(result.href).toBe('/title/Tom%20%26%20Jerry')
    })
  })

  describe('parseLinkContent - Typed links', () => {
    it('parses user type link', () => {
      const result = parseLinkContent('jaybonci[user]', '[jaybonci[user]]')
      expect(result).toEqual({
        type: LINK_TYPE.TYPED,
        title: 'jaybonci',
        nodetype: 'user',
        display: 'jaybonci',
        href: '/user/jaybonci'
      })
    })

    it('parses usergroup type link', () => {
      const result = parseLinkContent('gods[usergroup]', '[gods[usergroup]]')
      expect(result).toEqual({
        type: LINK_TYPE.TYPED,
        title: 'gods',
        nodetype: 'usergroup',
        display: 'gods',
        href: '/node/usergroup/gods'
      })
    })

    it('handles spaces before inner bracket', () => {
      const result = parseLinkContent('username [user]', '[username [user]]')
      expect(result.nodetype).toBe('user')
      expect(result.title).toBe('username')
    })

    it('lowercases nodetype', () => {
      const result = parseLinkContent('test[User]', '[test[User]]')
      expect(result.nodetype).toBe('user')
    })

    // #4532: the bracket-before-pipe ordering [title[type]|display] used to fall
    // through to the plain pipe-split, leaving "gate[user]" as the title and
    // producing a dead /title/gate[user] link. All four orderings must resolve
    // to the same typed link now.
    it('parses [title[type]|display] (bracket-before-pipe) — the #4532 regression', () => {
      const result = parseLinkContent("gate[user]|gate's", "[gate[user]|gate's]")
      expect(result).toEqual({
        type: LINK_TYPE.TYPED,
        title: 'gate',
        nodetype: 'user',
        display: "gate's",
        href: '/user/gate'
      })
    })

    it('parses [display|title[type]] (pipe-before-bracket) to the same typed link', () => {
      const result = parseLinkContent("gate's|gate[user]", "[gate's|gate[user]]")
      expect(result.type).toBe(LINK_TYPE.TYPED)
      expect(result.nodetype).toBe('user')
      expect(result.title).toBe('gate')
      expect(result.display).toBe("gate's")
      expect(result.href).toBe('/user/gate')
    })

    it('[title[type]] with no display still defaults display to the title', () => {
      const result = parseLinkContent('gate[user]', '[gate[user]]')
      expect(result.display).toBe('gate')
      expect(result.href).toBe('/user/gate')
    })

    it('honors an explicit display on a non-user typed link', () => {
      const result = parseLinkContent('Some Node[e2node]|see this', '[Some Node[e2node]|see this]')
      expect(result.type).toBe(LINK_TYPE.TYPED)
      expect(result.nodetype).toBe('e2node')
      expect(result.title).toBe('Some Node')
      expect(result.display).toBe('see this')
    })
  })

  describe('parseLinkContent - Writeup by author', () => {
    it('parses [title[by author]] format', () => {
      const result = parseLinkContent('My Writeup[by someuser]', '[My Writeup[by someuser]]')
      expect(result).toEqual({
        type: LINK_TYPE.USER_WRITEUP,
        title: 'My Writeup',
        author: 'someuser',
        display: 'My Writeup',
        href: '/user/someuser/writeups/My%20Writeup'
      })
    })

    it('handles "by" with different casing', () => {
      const result = parseLinkContent('Title[BY Author]', '[Title[BY Author]]')
      expect(result.type).toBe(LINK_TYPE.USER_WRITEUP)
      expect(result.author).toBe('Author')
    })

    it('parses [title[by author]|display] format', () => {
      const result = parseLinkContent('Long Title[by writer]|short', '[Long Title[by writer]|short]')
      expect(result.display).toBe('short')
      expect(result.title).toBe('Long Title')
    })
  })

  describe('parseLinkContent - Comment links', () => {
    it('parses [title[123]] format (comment ID)', () => {
      const result = parseLinkContent('Discussion[42]', '[Discussion[42]]')
      expect(result).toEqual({
        type: LINK_TYPE.COMMENT,
        title: 'Discussion',
        commentId: '42',
        display: 'Discussion',
        href: '/title/Discussion',
        anchor: 'debatecomment_42'
      })
    })
  })

  describe('parseLinkContent - Edge cases', () => {
    it('returns null for empty content', () => {
      expect(parseLinkContent('', '[]')).toBeNull()
    })

    it('returns null for whitespace-only content', () => {
      expect(parseLinkContent('   ', '[   ]')).toBeNull()
    })

    it('handles content with only HTML tags', () => {
      const result = parseLinkContent('<br><hr>', '[<br><hr>]')
      expect(result).toBeNull()
    })
  })

  describe('parseLinks', () => {
    it('returns empty array for empty string', () => {
      expect(parseLinks('')).toEqual([])
    })

    it('parses plain text without links', () => {
      const result = parseLinks('Just plain text')
      expect(result).toEqual([{ type: 'text', content: 'Just plain text' }])
    })

    it('parses single link', () => {
      const result = parseLinks('[node]')
      expect(result.length).toBe(1)
      expect(result[0].type).toBe(LINK_TYPE.INTERNAL)
      expect(result[0].title).toBe('node')
    })

    it('parses text with link in middle', () => {
      const result = parseLinks('Before [link] after')
      expect(result.length).toBe(3)
      expect(result[0]).toEqual({ type: 'text', content: 'Before ' })
      expect(result[1].type).toBe(LINK_TYPE.INTERNAL)
      expect(result[2]).toEqual({ type: 'text', content: ' after' })
    })

    it('parses multiple links', () => {
      const result = parseLinks('[one] and [two]')
      expect(result.length).toBe(3)
      expect(result[0].title).toBe('one')
      expect(result[1]).toEqual({ type: 'text', content: ' and ' })
      expect(result[2].title).toBe('two')
    })

    it('parses mixed external and internal links', () => {
      const result = parseLinks('Visit [https://reddit.com] or [home page]')
      expect(result.length).toBe(4)
      expect(result[1].type).toBe(LINK_TYPE.EXTERNAL)
      expect(result[3].type).toBe(LINK_TYPE.INTERNAL)
    })

    // Virgil's discussion messages (Everything::API::debatecomments, #4935)
    it('parses the discussion announcement and reply messages', () => {
      const announce = parseLinks('Make it known, [some noder[user]] just started a new discussion: [Content Editors: Style guide|Style guide[debate]].')
      expect(announce.filter((s) => s.type !== 'text').map((s) => [s.type, s.nodetype, s.title, s.display])).toEqual([
        [LINK_TYPE.TYPED, 'user', 'some noder', 'some noder'],
        [LINK_TYPE.TYPED, 'debate', 'Style guide', 'Content Editors: Style guide'],
      ])
      expect(announce[announce.length - 1]).toEqual({ type: 'text', content: '.' })

      const reply = parseLinks('Attention, [some noder[user]] just replied to [re: Style guide|Style guide[debate]].')
      expect(reply[1]).toMatchObject({ type: LINK_TYPE.TYPED, nodetype: 'user', title: 'some noder' })
      expect(reply[3]).toMatchObject({ type: LINK_TYPE.TYPED, nodetype: 'debate', title: 'Style guide', display: 're: Style guide' })
    })
  })

  describe('parseLinksToHtml', () => {
    it('converts simple internal link to HTML', () => {
      const result = parseLinksToHtml('[node title]')
      expect(result).toBe('<a href="/title/node%20title" class="e2-link" title="node title">node title</a>')
    })

    it('converts external link to HTML', () => {
      const result = parseLinksToHtml('[https://reddit.com]')
      expect(result).toBe('<a href="https://reddit.com" rel="nofollow" class="externalLink" target="_blank" title="https://reddit.com">https://reddit.com</a>')
    })

    it('converts external link with display text', () => {
      const result = parseLinksToHtml('[https://reddit.com|Reddit]')
      expect(result).toBe('<a href="https://reddit.com" rel="nofollow" class="externalLink" target="_blank" title="https://reddit.com">Reddit</a>')
    })

    it('converts external link with empty pipe to [link]', () => {
      const result = parseLinksToHtml('[https://reddit.com|]')
      expect(result).toBe('<a href="https://reddit.com" rel="nofollow" class="externalLink" target="_blank" title="https://reddit.com">[link]</a>')
    })

    it('converts typed link to HTML', () => {
      const result = parseLinksToHtml('[username[user]]')
      expect(result).toBe('<a href="/user/username" class="e2-link" title="username">username</a>')
    })

    it('converts pipelink to HTML', () => {
      const result = parseLinksToHtml('[target|display text]')
      expect(result).toBe('<a href="/title/target" class="e2-link" title="target">display text</a>')
    })

    it('converts user writeup link to HTML', () => {
      const result = parseLinksToHtml('[My Post[by author]]')
      expect(result).toBe('<a href="/user/author/writeups/My%20Post" class="e2-link" title="My Post">My Post</a>')
    })

    it('includes anchor for comment links', () => {
      const result = parseLinksToHtml('[Discussion[42]]')
      expect(result).toBe('<a href="/title/Discussion#debatecomment_42" class="e2-link" title="Discussion">Discussion</a>')
    })

    it('escapes HTML in display text', () => {
      // HTML tags are stripped from the title and display
      // This matches Perl behavior where tags inside links are removed
      const result = parseLinksToHtml('[<script>alert]')
      expect(result).toBe('<a href="/title/alert" class="e2-link" title="alert">alert</a>')
    })

    it('escapes ampersands in display text', () => {
      const result = parseLinksToHtml('[Tom & Jerry]')
      expect(result).toBe('<a href="/title/Tom%20%26%20Jerry" class="e2-link" title="Tom &amp; Jerry">Tom &amp; Jerry</a>')
    })

    it('preserves text around links', () => {
      const result = parseLinksToHtml('Check out [site] for more')
      expect(result).toBe('Check out <a href="/title/site" class="e2-link" title="site">site</a> for more')
    })

    it('handles multiple links in text', () => {
      const result = parseLinksToHtml('[one], [two], and [three]')
      expect(result).toContain('one</a>')
      expect(result).toContain('two</a>')
      expect(result).toContain('three</a>')
    })
  })

  describe('parseLinksToHtml - Hover text (title attribute)', () => {
    it('shows node title in hover for simple internal links', () => {
      const result = parseLinksToHtml('[some node]')
      expect(result).toContain('title="some node"')
    })

    it('shows target title (not display) in hover for pipelinks', () => {
      const result = parseLinksToHtml('[actual target|shown text]')
      expect(result).toContain('title="actual target"')
      expect(result).toContain('>shown text</a>')
    })

    it('shows URL in hover for external links', () => {
      const result = parseLinksToHtml('[https://example.com/page]')
      expect(result).toContain('title="https://example.com/page"')
    })

    it('shows URL in hover for external links with custom display', () => {
      const result = parseLinksToHtml('[https://google.com|Search Engine]')
      expect(result).toContain('title="https://google.com"')
      expect(result).toContain('>Search Engine</a>')
    })

    it('shows node title in hover for typed links', () => {
      const result = parseLinksToHtml('[adminuser[user]]')
      expect(result).toContain('title="adminuser"')
    })

    it('shows node title in hover for user writeup links', () => {
      const result = parseLinksToHtml('[Great Post[by author123]]')
      expect(result).toContain('title="Great Post"')
    })

    it('shows node title in hover for comment links', () => {
      const result = parseLinksToHtml('[Thread Title[99]]')
      expect(result).toContain('title="Thread Title"')
    })

    it('escapes HTML entities in hover title', () => {
      const result = parseLinksToHtml('[Tom & Jerry]')
      expect(result).toContain('title="Tom &amp; Jerry"')
    })

    it('escapes quotes in hover title', () => {
      const result = parseLinksToHtml('[He said "hello"]')
      expect(result).toContain('title="He said &quot;hello&quot;"')
    })
  })

  describe('parseLinksToHtml - Regression tests', () => {
    it('does not convert [link] text inside external link display', () => {
      // When external link uses [link] as display, that shouldn't get parsed again
      const result = parseLinksToHtml('[https://reddit.com|]')
      expect(result).toBe('<a href="https://reddit.com" rel="nofollow" class="externalLink" target="_blank" title="https://reddit.com">[link]</a>')
      // Should NOT contain nested links
      expect(result).not.toContain('"/title/')
    })

    it('handles consecutive links without text between', () => {
      const result = parseLinksToHtml('[one][two]')
      expect(result).toContain('/title/one')
      expect(result).toContain('/title/two')
    })

    it('does not parse URLs without brackets', () => {
      const result = parseLinksToHtml('Visit https://reddit.com for more')
      expect(result).toBe('Visit https://reddit.com for more')
    })

    it('handles complex URL with special characters', () => {
      const result = parseLinksToHtml('[https://example.com/search?q=hello+world&lang=en]')
      // The attribute is HTML-escaped; the browser resolves it to the original URL.
      expect(result).toContain('href="https://example.com/search?q=hello+world&amp;lang=en"')
      const div = document.createElement('div')
      div.innerHTML = result
      expect(div.querySelector('a').getAttribute('href')).toBe('https://example.com/search?q=hello+world&lang=en')
    })

    it('preserves unmatched brackets', () => {
      const result = parseLinksToHtml('Array[0] = value')
      // This should be treated as text since [0] alone isn't a valid link pattern
      expect(result).toBe('Array<a href="/title/0" class="e2-link" title="0">0</a> = value')
    })

    // #4060 — DOMPurify entity-encodes '&' before parseLinks runs over the
    // sanitized HTML. Without decoding entities inside bracket content, a
    // title like "Sense & Sensibility" reaches the link builder as
    // "Sense &amp; Sensibility" and produces a dead URL plus a display
    // showing the literal text "&amp".
    it('decodes &amp; inside bracket content so titles with & link correctly (#4060)', () => {
      const result = parseLinksToHtml('[Sense &amp; Sensibility]')
      // URL uses the decoded title — single %26 (encoded &), no literal "amp"
      expect(result).toContain('href="/title/Sense%20%26%20Sensibility"')
      // Display text shows a single escaped entity that browsers render as "&"
      expect(result).toContain('>Sense &amp; Sensibility<')
      // No double-escaped "amp" should leak through to either attribute or text
      expect(result).not.toContain('amp;amp')
      expect(result).not.toContain('%26amp')
    })

    it('decodes &amp; in pipelinks too', () => {
      const result = parseLinksToHtml('[Sense &amp; Sensibility|sense and sensibility]')
      expect(result).toContain('href="/title/Sense%20%26%20Sensibility"')
      expect(result).toContain('>sense and sensibility<')
    })

    it('does not double-decode entities that survive DOMPurify', () => {
      // If a user literally typed "&amp;amp;" hoping to encode "&amp;", the
      // first decode turns it into "&amp;", which is what they wanted. We do
      // not run the decoder twice.
      const result = parseLinksToHtml('[X &amp;amp; Y]')
      // After one decode: "X &amp; Y" → encoded URL has %26amp%3B (literal "&amp;")
      expect(result).toContain('href="/title/X%20%26amp%3B%20Y"')
    })
  })

  // #4534: inline HTML (abbr/acronym/formatting) in a pipelink DISPLAY is preserved
  // rather than stripped. parseLinksToHtml runs downstream of DOMPurify (which has
  // already removed script/iframe/on*/<a>), so we keep an inline subset and drop
  // block tags + nested anchors. Restores James's <abbr>-mouseover easter-eggs.
  describe('inline HTML in pipelink display (#4534)', () => {
    it('preserves <abbr> with its title in the display (the reported regression)', () => {
      const result = parseLinksToHtml('[go|<abbr title="mouseover easter egg">show</abbr>]')
      expect(result).toBe('<a href="/title/go" class="e2-link" title="go"><abbr title="mouseover easter egg">show</abbr></a>')
    })

    it('parseLinkContent exposes both plain display and displayHtml', () => {
      const seg = parseLinkContent('go|<abbr title="egg">show</abbr>', '[go|<abbr title="egg">show</abbr>]')
      expect(seg.display).toBe('show')                                 // plain text (React/LinkNode path)
      expect(seg.displayHtml).toBe('<abbr title="egg">show</abbr>')    // inline HTML (string path)
    })

    it('preserves inline formatting tags (b/i/sup/etc.)', () => {
      expect(parseLinksToHtml('[go|<b>bold</b>]')).toContain('<b>bold</b>')
      expect(parseLinksToHtml('[go|H<sub>2</sub>O]')).toContain('H<sub>2</sub>O')
    })

    it('drops block tags but keeps their text (no block-in-inline)', () => {
      const result = parseLinksToHtml('[go|<table><tr><td>x</td></tr></table>show]')
      expect(result).not.toContain('<table')
      expect(result).toContain('>xshow<')
    })

    it('drops nested anchors (would break the outer link)', () => {
      const result = parseLinksToHtml('[go|<a href="http://evil">x</a>click]')
      // exactly one anchor (the outer e2-link), no nested <a>
      expect(result.match(/<a /g)).toHaveLength(1)
      expect(result).toContain('>xclick<')
    })

    it('strips on*-handler attributes from preserved inline tags (defense-in-depth)', () => {
      const result = parseLinksToHtml('[go|<abbr title="t" onclick="alert(1)">x</abbr>]')
      expect(result).toContain('<abbr title="t">x</abbr>')
      expect(result).not.toContain('onclick')
    })

    it('leaves a plain-text display untouched (no displayHtml added)', () => {
      const seg = parseLinkContent('go|just text', '[go|just text]')
      expect(seg.display).toBe('just text')
      expect(seg.displayHtml).toBeUndefined()
      expect(parseLinksToHtml('[go|just text]')).toBe('<a href="/title/go" class="e2-link" title="go">just text</a>')
    })
  })

  describe('generated markup', () => {
    const LINK_ATTRS = ['href', 'class', 'title', 'rel', 'target']
    const anchors = (html) => {
      const div = document.createElement('div')
      div.innerHTML = html
      return [...div.querySelectorAll('a')]
    }
    const attrNames = (el) => [...el.attributes].map((a) => a.name).sort()

    it('only nodetype names make typed links', () => {
      expect(parseLinksToHtml('[root[user]]')).toContain('href="/user/root"')
      expect(parseLinksToHtml('[some node[oppressor_superdoc]]')).toContain('href="/node/oppressor_superdoc/some%20node"')
      for (const input of ['[thing[not a type!]]', '[thing[a/b]]', '[thing[a&quot;b]]', '[shown|thing[a.b]]']) {
        expect(anchors(parseLinksToHtml(input)).filter((a) => /^\/(?!title\/)/.test(a.getAttribute('href') || ''))).toEqual([])
      }
    })

    it('links carry only the attributes the parser writes', () => {
      const inputs = [
        '[thing[a&quot;b]]',
        '[a&quot; b[user]]',
        '[shown &quot;x|target]',
        '[https://example.com/a?b=1&c=2|ext]',
        '[gate[user]|it&#039;s]',
      ]
      for (const input of inputs) {
        for (const a of anchors(parseLinksToHtml(input))) {
          for (const name of attrNames(a)) expect(LINK_ATTRS).toContain(name)
        }
      }
    })

    it('display tags keep only their allowed attributes, however they are written', () => {
      for (const display of ['<abbr title="T" x="1">A</abbr>', '<abbr/x="1"/title="T">A</abbr>', "<abbr title='T'\tx=1>A</abbr>"]) {
        const [a] = anchors(parseLinksToHtml(`[target|${display}]`))
        const abbr = a.querySelector('abbr')
        expect(attrNames(abbr)).toEqual(['title'])
        expect(abbr.getAttribute('title')).toBe('T')
        expect(attrNames(a).every((n) => LINK_ATTRS.includes(n))).toBe(true)
      }
    })

    it('escapes attribute values it keeps', () => {
      const html = parseLinksToHtml('[target|<abbr title="a &amp; &lt;b&gt;">x</abbr>]')
      expect(html).toContain('title="a &amp; &lt;b&gt;"')
      const [a] = anchors(html)
      expect(a.querySelector('abbr').getAttribute('title')).toBe('a & <b>')
    })
  })
})
