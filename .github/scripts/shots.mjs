// Presenter and audience side by side: a vote on one shows up on the other.
// Usage: node shots.mjs <app-url> <out-dir>
import { chromium } from 'playwright';

const [base, out] = process.argv.slice(2);
const browser = await chromium.launch();
const errors = [];
const watch = (p) => p.on('pageerror', (e) => errors.push(e.message));

const home = await browser.newPage({ viewport: { width: 1280, height: 860 }, deviceScaleFactor: 2 });
watch(home);
await home.goto(base);
await home.locator('#demo').waitFor();
await home.screenshot({ path: `${out}/home.png` });

const presenter = await browser.newPage({ viewport: { width: 1280, height: 860 }, deviceScaleFactor: 2 });
watch(presenter);
await presenter.goto(`${base}present/demo-presenter-screen`);
await presenter.getByText('9 votes').waitFor();

const phone = await browser.newPage({ viewport: { width: 390, height: 780 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true });
watch(phone);
await phone.goto(`${base}p/TEAM24`);
await phone.getByRole('button', { name: 'Friday' }).click();
await phone.getByText('Your vote is in').waitFor();
await phone.screenshot({ path: `${out}/phone.png` });

await presenter.getByText('10 votes').waitFor({ timeout: 10_000 });
await presenter.screenshot({ path: `${out}/presenter.png` });

await browser.close();
if (errors.length) {
  console.error(errors.join('\n'));
  process.exit(1);
}
