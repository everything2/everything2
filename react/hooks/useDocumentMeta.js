import { useEffect } from 'react'

// [element, naming attribute, name, attribute holding the value, value], in the server's order
// (Everything::HTMLShell::_render_head)
const tagsFor = ({ canonical, description, robots, og, twitter }) => [
  ['link', 'rel', 'canonical', 'href', canonical],
  ['meta', 'name', 'robots', 'content', robots],
  ['meta', 'name', 'description', 'content', description],
  ['meta', 'property', 'og:type', 'content', og.type],
  ['meta', 'property', 'og:url', 'content', og.url],
  ['meta', 'property', 'og:title', 'content', og.title],
  ['meta', 'property', 'og:description', 'content', og.description],
  ['meta', 'property', 'og:site_name', 'content', og.site_name],
  ['meta', 'property', 'og:image', 'content', og.image.url],
  ['meta', 'property', 'og:image:width', 'content', og.image.width],
  ['meta', 'property', 'og:image:height', 'content', og.image.height],
  ['meta', 'property', 'og:image:alt', 'content', og.image.alt],
  ['meta', 'property', 'article:published_time', 'content', og.published_time],
  ['meta', 'name', 'twitter:card', 'content', twitter.card],
  ['meta', 'name', 'twitter:title', 'content', twitter.title],
  ['meta', 'name', 'twitter:description', 'content', twitter.description],
  ['meta', 'name', 'twitter:image', 'content', twitter.image]
]

// These change one thing in the head and return a function that puts it back

const setTag = ([element, key, name, attribute, value]) => {
  const there = document.head.querySelector(`${element}[${key}="${name}"]`)
  if (value === undefined || value === null) {
    if (!there) return () => {}
    there.remove()
    return () => document.head.append(there)
  }
  const tag = there || document.createElement(element)
  const before = tag.getAttribute(attribute)
  tag.setAttribute(attribute, value)
  if (there) return () => there.setAttribute(attribute, before)
  tag.setAttribute(key, name)
  document.head.append(tag)
  return () => tag.remove()
}

const setTitle = (title) => {
  const before = document.title
  document.title = title
  return () => { document.title = before }
}

const setStructuredData = (data) => {
  const there = document.head.querySelector('script[type="application/ld+json"]')
  const script = there || document.createElement('script')
  const before = script.textContent
  script.textContent = JSON.stringify(data)
  if (there) return () => { there.textContent = before }
  script.type = 'application/ld+json'
  document.head.append(script)
  return () => script.remove()
}

/**
 * Makes the page's <head> say what this page is: title, canonical address, description, robots,
 * link preview tags and structured data. meta is what /api/pagestate gives (Everything::PageMetadata);
 * with none, the head stays as the server sent it, which is right for the first page.
 *
 * The server's own tags are changed in place. When meta changes or the component goes away, they
 * go back to what they were.
 */
export const useDocumentMeta = (meta) => {
  useEffect(() => {
    if (!meta) return undefined
    const undo = [setTitle(meta.title), ...tagsFor(meta).map(setTag), setStructuredData(meta.jsonLd)]
    return () => undo.forEach((putBack) => putBack())
  }, [meta])
}

export default useDocumentMeta
