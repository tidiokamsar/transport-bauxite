const { chromium } = require('@playwright/test');
(async () => {
  const [src, out, clic] = process.argv.slice(2);
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1600, height: 1000 } });
  await p.goto('file:///' + src);
  await p.waitForTimeout(1500);
  if (clic) { await p.getByText(clic, { exact: false }).first().click().catch(() => {}); await p.waitForTimeout(800); }
  const titres = await p.$$eval('h1,h2,h3,nav a,button', (els) => els.slice(0, 80).map((e) => e.textContent.trim().replace(/\s+/g, ' ')).filter(Boolean));
  console.log(titres.join(' | ').slice(0, 1800));
  await p.screenshot({ path: out });
  await b.close();
})();
