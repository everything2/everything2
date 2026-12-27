import React from 'react'
import { showPage } from '../../test-utils'
import Ipfrom from './Ipfrom'

afterEach(() => { delete global.fetch })

it.each([
  ['their address', { success: 1, ip: '192.0.2.7' }, "Looks like you're coming from 192.0.2.7Hope that helps."],
  ["that it can't tell", { success: 1, ip: null }, "Looks like you're coming from unknownHope that helps."],
  ['why it failed', { success: 0, error: 'Try later' }, 'Try later'],
])('tells them %s', async (_, answer, text) => {
  const { container } = await showPage(<Ipfrom />, '/api/ipfrom', answer)
  expect(container.textContent).toBe(text)
})
