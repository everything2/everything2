const { defineConfig, devices } = require('@playwright/test')

// Test pages carry the live site's Google Analytics and AdSense tags. Unblocked, every run counts as
// visits and ad requests, and a slow Google server can hold a test up. Only these hosts: signing up
// needs reCAPTCHA, on www.google.com and gstatic.com.
const BLOCKED_HOSTS = [
  '*.googletagmanager.com',
  '*.google-analytics.com',
  'analytics.google.com',
  '*.googlesyndication.com',
  '*.doubleclick.net',
  '*.googleadservices.com',
  '*.adtrafficquality.google',
]

/**
 * Playwright E2E Testing Configuration for Everything2
 *
 * This configuration runs headless browser tests against the local development
 * environment to verify UI behavior, animations, and user interactions.
 */

module.exports = defineConfig({
  testDir: './tests/e2e',

  // Maximum time one test can run for
  timeout: 30000,

  // Test execution settings
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 2 : 0,
  workers: process.env.CI ? 1 : 3,

  // Reporter to use
  reporter: [
    ['html'],
    ['list']
  ],

  use: {
    // Base URL for all tests
    // (tools/slot.sh sets E2_BASE_URL for a second dev site)
    baseURL: process.env.E2_BASE_URL || 'http://localhost:9080',

    // Run headless by default (use --headed flag to show browser)
    headless: true,

    launchOptions: {
      args: [`--host-resolver-rules=${BLOCKED_HOSTS.map((host) => `MAP ${host} ~NOTFOUND`).join(',')}`],
    },

    // Capture screenshots on failure
    screenshot: 'only-on-failure',

    // Every test would be recorded, only for the recording of each one that passes to be thrown away.
    // To see what a failing test did, run it again with E2E_TRACE=1.
    video: process.env.E2E_TRACE ? 'retain-on-failure' : 'off',
    trace: process.env.E2E_TRACE ? 'retain-on-failure' : 'off',

    // Browser viewport
    viewport: { width: 1280, height: 720 },
  },

  // Configure projects for different browsers
  projects: [
    {
      name: 'chromium',
      use: { ...devices['Desktop Chrome'] },
    },
  ],

  // Run local dev server before starting tests (optional)
  // webServer: {
  //   command: './docker/devbuild.sh',
  //   url: 'http://localhost:9080',
  //   reuseExistingServer: !process.env.CI,
  // },
})
