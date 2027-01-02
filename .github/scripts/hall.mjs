// Checks the page that visitors open, then takes its pictures.
//  1. The browser copy (demo/room.js) shows the same session as the real server: same deck, votes and Q&A.
//  2. A vote on the phone moves the big screen, a question of the visitor's own gets answers, nothing logs an error.
//  3. axe finds no accessibility faults, on a desktop or a phone.
// Usage: node hall.mjs <server-url> <site-url> <out-dir>
import assert from 'node:assert/strict';
import { chromium } from 'playwright';
import AxeBuilder from '@axe-core/playwright';

const [server, site, out] = process.argv.slice(2);
const browser = await chromium.launch();
const errors = [];
const open = async (options, url) => {
  const page = await (await browser.newContext(options)).newPage();
  page.on('pageerror', (e) => errors.push(e.message));
  page.on('console', (m) => m.type() === 'error' && errors.push(m.text()));
  await page.goto(url);
  return page;
};

if (server !== '-') {
  const words = async (page, sel) => (await page.locator(sel).innerText()).replace(/\s+/g, ' ').trim();
  const real = await open({ viewport: { width: 1440, height: 900 } }, `${server}present/demo-presenter-screen`);
  await real.locator('[data-phx-main].phx-connected').waitFor();
  const copy = await open({ viewport: { width: 1440, height: 900 } }, `${site}screen.html?still`);
  for (const sel of ['.session-title', '#joinbox', '#deck', '.stage-inner', '#qa-panel']) assert.equal(await words(copy, sel), await words(real, sel), sel);
  for (const page of [real, copy]) await page.locator('.deck-main').first().click();
  await copy.getByText('Question 1 of 4').waitFor();
  await real.getByText('Question 1 of 4').waitFor();
  assert.equal(await words(copy, '.stage-inner'), await words(real, '.stage-inner'), 'ratings');
  await real.locator('.deck-main').nth(1).click(); // as it was, for the pictures taken next
  await real.getByText('Question 2 of 4').waitFor();
  console.log('the browser copy shows the same session as the server');
  await real.close();
  await copy.close();
}

for (const [name, options] of [
  ['hall', { viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 }],
  ['hall-phone', { viewport: { width: 390, height: 844 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true }],
]) {
  const page = await open(options, site);
  const phone = page.frameLocator('#phone');
  const screen = page.frameLocator('#screen');
  const before = parseInt(await screen.locator('#total').innerText(), 10);
  await phone.getByRole('button', { name: 'Friday' }).click();
  await phone.getByText('Your answer is in').waitFor();
  assert.ok(parseInt(await screen.locator('#total').innerText(), 10) > before, 'the vote reached the screen');
  await page.waitForTimeout(900);
  await page.screenshot({ path: `${out}/${name}.png` });
  await page.locator('#next').click();
  await phone.locator('input[name=text]').fill('Momentum');
  await phone.getByRole('button', { name: 'Send' }).click();
  await phone.getByText('1 of 3 sent').waitFor();
  await page.waitForTimeout(900);
  await page.screenshot({ path: `${out}/${name}-words.png` });
  if (name === 'hall') {
    // The presenter takes a word off the cloud, and brings it back.
    await screen.locator('#cloud button', { hasText: 'bold' }).click();
    await screen.locator('#hide-word').click();
    await screen.locator('#cloud button', { hasText: 'bold' }).waitFor({ state: 'detached' });
    await screen.locator('#show-words').click();
    await screen.locator('#cloud button', { hasText: 'bold' }).waitFor();
  }
  await page.locator('#own').click();
  await screen.locator('[name=prompt]').fill('Which perk should we add next?');
  await screen.locator('[name=options]').fill('Learning budget\nHome office allowance\nExtra day off');
  await page.screenshot({ path: `${out}/${name}-editor.png` });
  await screen.getByRole('button', { name: 'Save' }).click();
  await screen.getByText('5 votes').waitFor({ timeout: 40_000 });
  await page.screenshot({ path: `${out}/${name}-own.png` });
  await phone.locator('#tab-qa').click();
  await phone.locator('.upvote').first().click();
  await phone.locator('.upvote.voted').waitFor();
  const { violations } = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze();
  assert.deepEqual(violations.map((v) => `${v.id}: ${v.nodes[0].target}`), [], `axe on ${name}`);
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  assert.equal(wide, 0, 'no sideways scrolling');
  console.log(`${name}: vote, word, own question and upvote work; axe is clean`);
}
await browser.close();
assert.deepEqual(errors, [], 'browser errors');
