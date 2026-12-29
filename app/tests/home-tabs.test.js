const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..', 'public');
const html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
const module1Js = fs.readFileSync(path.join(root, 'js', 'module1.js'), 'utf8');
const module2Js = fs.readFileSync(path.join(root, 'js', 'module2.js'), 'utf8');

const NEW_TABS = ['m2-lich-su-hang', 'm2-lich-su-diem', 'm2-kiem-tra-cong'];
const REMOVED = ['m2-dang-ky-mua-goi', 'm2-ghi-diem-xet-hang'];

test('home member group has 3 cards and matching panels for history features', () => {
  const panelStart = html.indexOf('data-home-group-panel="hoi-vien"');
  assert.ok(panelStart > 0, 'member group panel must exist');
  const panelEnd = html.indexOf('data-home-group-panel="checkin-pt"', panelStart);
  const memberGroup = html.slice(panelStart, panelEnd);

  for (const tab of NEW_TABS) {
    assert.ok(memberGroup.includes(`data-home-tab="${tab}"`), `missing card ${tab}`);
    assert.ok(html.includes(`data-tab-panel="${tab}"`), `missing panel ${tab}`);
  }
  for (const tab of REMOVED) {
    assert.ok(!html.includes(tab), `removed tab still present: ${tab}`);
  }
});

test('TAB_GROUP maps history tabs to hoi-vien and drops removed tabs', () => {
  for (const tab of NEW_TABS) {
    assert.ok(
      module1Js.includes(`'${tab}': 'hoi-vien'`),
      `TAB_GROUP missing mapping for ${tab}`,
    );
  }
  for (const tab of REMOVED) {
    assert.ok(!module1Js.includes(tab), `removed tab still in TAB_GROUP: ${tab}`);
  }
});

test('frontend M2 calls history APIs and no longer calls removed endpoints', () => {
  assert.ok(module2Js.includes('/api/m2/lich-su-hang'));
  assert.ok(module2Js.includes('/api/m2/lich-su-diem'));
  for (const endpoint of [
    '/api/m2/danh-muc',
    '/api/m2/dang-ky-mua-goi',
    '/api/m2/hoa-don-chua-ghi-diem',
    '/api/m2/ghi-diem-xet-hang',
  ]) {
    assert.ok(!module2Js.includes(endpoint), `removed endpoint still called: ${endpoint}`);
  }
});
