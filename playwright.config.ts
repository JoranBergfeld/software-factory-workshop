import { defineConfig, devices } from '@playwright/test';

export default defineConfig({
  testDir: './e2e',
  fullyParallel: false,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 2 : 0,
  workers: 1,
  reporter: [['html', { open: 'never' }]],
  use: {
    baseURL: 'http://localhost:5045',
    trace: 'on-first-retry',
    ...devices['Desktop Chrome'],
  },
  projects: [
    {
      name: 'shop',
      testMatch: '**/*.spec.ts',
    },
  ],
  webServer: {
    command: 'node app/serve.mjs',
    url: 'http://localhost:5045',
    reuseExistingServer: !process.env.CI,
    timeout: 30_000,
  },
});
