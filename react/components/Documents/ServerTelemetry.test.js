import React from 'react'
import { screen, showPage } from '../../test-utils'
import ServerTelemetry from './ServerTelemetry'

afterEach(() => { delete global.fetch })

const panel = (name) => screen.getByRole('heading', { name }).nextSibling.textContent

describe('ServerTelemetry', () => {
  it('shows each report under its heading', async () => {
    await showPage(<ServerTelemetry />, '/api/server_telemetry', {
      success: 1, worker_count: 14, apache_count: 2, app_workers: 'starman master --workers 14',
      memory_analysis: 'used 900 MB', health_check: 'all well', cron_status: 'Cron subsystem: DEGRADED  --  1 failing',
    })
    expect(panel('Cron Subsystem')).toBe('Cron subsystem: DEGRADED  --  1 failing')
    expect(panel('App Workers (14 Starman · 2 apache front)')).toBe('starman master --workers 14')
    expect(panel('Memory Analysis')).toBe('used 900 MB')
    expect(panel('Cloud Health Check')).toBe('all well')
  })

  it('says which reports came back empty', async () => {
    await showPage(<ServerTelemetry />, '/api/server_telemetry', {
      success: 1, worker_count: 0, apache_count: 0, app_workers: '', memory_analysis: '', health_check: '', cron_status: '',
    })
    expect(panel('Cron Subsystem')).toBe('No cron status available')
    expect(panel('App Workers (0 Starman · 0 apache front)')).toBe('No Starman workers found')
    expect(panel('Memory Analysis')).toBe('No memory analysis available')
    expect(panel('Cloud Health Check')).toBe('No health check data available')
  })

  it('shows why not to anyone else', async () => {
    const { container } = await showPage(<ServerTelemetry />, '/api/server_telemetry', { success: 0, error: 'Staff only' })
    expect(container.textContent).toBe('Staff only')
  })
})
