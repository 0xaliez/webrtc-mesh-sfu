// test-local.js - opens 2 fake clients against the local mesh server and prints their stats
// Run: node test-local.js   (server.js must be running in another terminal)
const { chromium } = require('playwright');

(async () => {
  const secs = Number(process.env.SECS || 15);          // how long the call runs
  const browser = await chromium.launch({
    headless: process.env.HEADED !== '1',                // HEADED=1 shows real windows
    args: [
      '--use-fake-device-for-media-stream',   // test-pattern camera
      '--use-fake-ui-for-media-stream'        // skip the permission prompt
    ]
  });

  const pages = [];
  for (let i = 0; i < 2; i++) {
    const ctx = await browser.newContext();
    const page = await ctx.newPage();
    page.on('console', m => { if (m.type() === 'error') console.log('client', i + 1, 'console error:', m.text()); });
    await page.goto('http://localhost:8080');
    pages.push(page);
  }

  await new Promise(r => setTimeout(r, secs * 1000));   // let the call run

  for (const [i, page] of pages.entries()) {
    const rows = await page.evaluate(() => window.statsLog.slice(-3));
    console.log('client', i + 1, 'last 3 seconds:');
    rows.forEach(r => console.log('  ', JSON.stringify(r)));
  }

  await browser.close();
})();
