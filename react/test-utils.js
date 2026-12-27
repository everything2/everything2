import { render, screen, within, fireEvent, act, waitFor } from '@testing-library/react';

/**
 * Custom render function that wraps components with common providers
 * Extend this as needed when you add context providers, routers, etc.
 */
export function renderWithProviders(
  ui,
  {
    e2Override = {},
    ...renderOptions
  } = {}
) {
  // Merge e2 override with default global.e2
  const originalE2 = global.e2;
  global.e2 = {
    ...originalE2,
    ...e2Override,
  };

  const result = render(ui, renderOptions);

  // Cleanup: restore original e2
  global.e2 = originalE2;

  return result;
}

/**
 * Create a mock e2 user object
 */
export function createMockUser(overrides = {}) {
  return {
    user_id: 12345,
    username: 'testuser',
    is_guest: false,
    title: 'Test User',
    level: 5,
    ...overrides,
  };
}

/**
 * Create a mock e2 guest user object
 */
export function createMockGuest() {
  return {
    user_id: 0,
    username: 'Guest',
    is_guest: true,
    title: 'Guest User',
    level: 0,
  };
}

/**
 * Create a mock e2 node object
 */
export function createMockNode(overrides = {}) {
  return {
    node_id: 99999,
    title: 'Test Node',
    type: 'writeup',
    author_user: 12345,
    createtime: 1700000000,
    ...overrides,
  };
}

/**
 * Create a complete mock e2 config object
 */
export function createMockE2Config(overrides = {}) {
  return {
    user: createMockUser(),
    node: createMockNode(),
    lastnode_id: 0,
    collapsedNodelets: '',
    fxDuration: 200,
    autoChat: false,
    ...overrides,
  };
}

/**
 * Mock fetch for API testing
 * Usage: mockFetch(200, { data: 'test' })
 */
export function mockFetch(status = 200, responseData = {}) {
  global.fetch = jest.fn(() =>
    Promise.resolve({
      ok: status >= 200 && status < 300,
      status,
      json: () => Promise.resolve(responseData),
      text: () => Promise.resolve(JSON.stringify(responseData)),
    })
  );
  return global.fetch;
}

/**
 * Wait for async operations to complete
 * Useful for testing components with useEffect, async data loading, etc.
 */
export async function waitForAsync() {
  return new Promise(resolve => setTimeout(resolve, 0));
}

/**
 * Create a mock React portal container
 * Useful for testing components that use portals
 */
export function createPortalContainer(id = 'portal-root') {
  const container = document.createElement('div');
  container.setAttribute('id', id);
  document.body.appendChild(container);
  return container;
}

/**
 * Cleanup portal container
 */
export function cleanupPortalContainer(id = 'portal-root') {
  const container = document.getElementById(id);
  if (container) {
    document.body.removeChild(container);
  }
}

// Re-export everything from React Testing Library
export * from '@testing-library/react';
export { default as userEvent } from '@testing-library/user-event';

/**
 * Answer fetch() by path: mockApi({ '/api/topic_archive': { success: 1, entries: [] } }).
 * An answer is the JSON body, or a function of (url, options) returning it; undefined is a 404.
 * Returns the jest mock, whose calls hold what was asked.
 */
export function mockApi(answers = {}) {
  global.fetch = jest.fn(async (url, options) => {
    const answer = answers[url.split('?')[0]];
    const body = typeof answer === 'function' ? answer(url, options) : answer;
    return { ok: body !== undefined, status: body === undefined ? 404 : 200, json: async () => body ?? {} };
  });
  return global.fetch;
}

/**
 * Press a button in the open dialog (the top one, if there are two), e.g. answerDialog('Delete') or answerDialog('Cancel').
 * Twice in a row is a double click: it must not do the thing twice.
 */
export function answerDialog(name) {
  const button = within(screen.getAllByRole('dialog').pop()).getByRole('button', { name });
  fireEvent.click(button);
  fireEvent.click(button);
}

/**
 * A page that loads from one address and then saves: mockPage('/api/weblogmenu', { success: 1, ... }, post).
 * The GET is answered as given (anything but that address is a 404), and every POST goes to the jest
 * mock you pass, so its calls are only the page's own requests.
 */
export function mockPage(path, answer, post) {
  global.fetch = jest.fn(async (url, options) => {
    if (options?.method === 'POST') return post(url, options);
    return url.split('?')[0] === path
      ? { ok: true, status: 200, json: async () => answer }
      : { ok: false, status: 404, json: async () => ({}) };
  });
  return global.fetch;
}

/**
 * Show a page once it has loaded: showPage(<Nodeshells />, '/api/nodeshells/recent', { success: 1, ... }).
 * Returns what render() does. post is mockPage's.
 */
export async function showPage(ui, path, answer, post) {
  mockPage(path, answer, post);
  const view = render(ui);
  await waitFor(() => expect(view.container.textContent).not.toMatch(/Loading/));
  return view;
}

/**
 * Open the page at an address, e.g. openAt('?username=root') or openAt('?page=2', '/title/Foo')
 */
export function openAt(search = '', pathname = '/title/Page') {
  window.location = { href: `http://localhost${pathname}${search}`, pathname, search, hash: '' };
}

/**
 * Go to another browser tab, or come back: showTab(false), then showTab(true)
 */
export async function showTab(visible) {
  Object.defineProperty(document, 'hidden', { configurable: true, writable: true, value: !visible })
  await act(async () => { document.dispatchEvent(new Event('visibilitychange')) })
}
