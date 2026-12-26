const { chromium } = require('playwright');
const { PDFDocument } = require('pdf-lib');
const assert = require('node:assert/strict');

(async () => {
  const browser = await chromium.launch({ headless: true });
  try {
    for (const prefix of ['', 'ar/']) {
      const page = await browser.newPage();
      await page.addInitScript(() => {
        window.__printCalls = 0;
        window.print = () => { window.__printCalls++; };
      });
      await page.goto('http://127.0.0.1:4173/learn/' + prefix + 'index.html');
      const link = page.locator('a').filter({ has: page.locator('#print-button') });
      assert.equal(await link.count(), 1, 'mdBook print link must be an anchor');
      await link.click();
      await page.waitForURL('**/print.html');
      await page.waitForFunction(() => window.__printCalls >= 1);

      const headings = await page.locator('.content main h1').count();
      assert.ok(headings > 10, prefix + ' print page should include multiple chapters');

      await page.emulateMedia({ media: 'print' });
      const hidden = await page.locator('.content main .ylang-scroll-reveal').evaluateAll(
        nodes => nodes.filter(node => {
          const style = getComputedStyle(node);
          return style.opacity === '0' || style.visibility === 'hidden' || style.display === 'none';
        }).length
      );
      assert.equal(hidden, 0, prefix + ' hidden print blocks');

      // The retry control is intentionally hidden on paper, so click it in screen mode.
      await page.emulateMedia({ media: 'screen' });
      const before = await page.evaluate(() => window.__printCalls);
      await page.locator('.ylang-print-action').click();
      assert.equal(await page.evaluate(() => window.__printCalls), before + 1);

      const pdf = await page.pdf({ format: 'A4', printBackground: true });
      assert.ok(pdf.length > 10000, prefix + ' PDF is unexpectedly small');
      const parsedPdf = await PDFDocument.load(pdf);
      assert.ok(parsedPdf.getPageCount() > 5, prefix + ' PDF should contain multiple printed pages');
      await page.close();
    }
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
