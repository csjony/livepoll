// Screenshots of the demo session: the presenter console and a phone in the audience,
// side by side, so each answer from the phone shows up on the big screen.
// Usage: node shots.mjs <app-url> <out-dir>
import { chromium } from 'playwright';

const [base, out] = process.argv.slice(2);
const browser = await chromium.launch();
const errors = [];
const watch = (p) => p.on('pageerror', (e) => errors.push(e.message));
const pause = (ms) => new Promise((r) => setTimeout(r, ms));
// A click before the LiveView socket joins is lost, so wait for it.
const connected = (p) => p.locator('[data-phx-main].phx-connected').waitFor();

const home = await browser.newPage({ viewport: { width: 1280, height: 860 }, deviceScaleFactor: 2 });
watch(home);
await home.goto(base);
await home.locator('#demo').waitFor();
await home.screenshot({ path: `${out}/home.png` });

const presenter = await browser.newPage({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 });
watch(presenter);
await presenter.goto(`${base}present/demo-presenter-screen`);
await connected(presenter);
await presenter.getByText('28 votes').waitFor();

const phone = await browser.newPage({ viewport: { width: 390, height: 780 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true });
watch(phone);
await phone.goto(`${base}p/TEAM24`);
await connected(phone);
await phone.getByRole('button', { name: 'Friday' }).click();
await phone.getByText('Your answer is in').waitFor();
await phone.screenshot({ path: `${out}/phone.png` });

await presenter.getByText('29 votes').waitFor({ timeout: 10_000 });
for (const emoji of ['🎉', '👏', '❤️']) {
  await phone.locator(`#reactions-bar button[phx-value-emoji="${emoji}"]`).click();
  await pause(750);
}
await pause(400);
await presenter.screenshot({ path: `${out}/presenter.png` });

// Word cloud: the presenter moves on, the phone follows and sends a word.
await presenter.locator('#next').click();
await phone.getByText('One word for next year?').waitFor();
await phone.locator('#word-form input').fill('Momentum');
await phone.locator('#word-form button').click();
await phone.getByText('1 of 3 sent').waitFor();
await pause(600);
await phone.screenshot({ path: `${out}/phone-words.png` });
await pause(500);
await presenter.screenshot({ path: `${out}/cloud.png` });

// Rating question.
await presenter.locator('.deck-item').first().locator('.deck-main').click();
await phone.getByText('How was this quarter for you?').waitFor();
await phone.locator('#rate-4').click();
await phone.getByText('34 ratings').waitFor();
await presenter.getByText('34 ratings').waitFor();
await presenter.screenshot({ path: `${out}/rating.png` });

// Audience Q&A on the phone.
await phone.locator('#tab-qa').click();
await phone.locator('#ask-form textarea').fill('Could we record the all-hands for people in other time zones?');
await phone.locator('#ask-form button[type=submit]').click();
await phone.getByText('Your question is in').waitFor();
await phone.locator('.ask').first().locator('.upvote').click();
await pause(300);
await phone.screenshot({ path: `${out}/phone-qa.png` });

// The question editor.
await presenter.locator('#add-question').click();
await presenter.locator('#question-form').waitFor();
await presenter.locator('#question-form input[name="question[prompt]"]').fill('Which perk should we add next?');
await presenter.locator('#question-form textarea').fill('Learning budget\nHome office allowance\nExtra day off');
await pause(300);
await presenter.screenshot({ path: `${out}/editor.png` });

await browser.close();
if (errors.length) {
  console.error(errors.join('\n'));
  process.exit(1);
}
