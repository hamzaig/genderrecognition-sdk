'use strict';
// Runs Code.gs in a sandbox with stand-ins for the Apps Script services.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

const source = fs.readFileSync(path.join(__dirname, '..', 'Code.gs'), 'utf8');
const reply = (status, body) => ({ getResponseCode: () => status, getContentText: () => JSON.stringify(body) });

function load({ key = 'k', answer, values = [['Maria'], [''], ['Alex']], confirm = 'OK' } = {}) {
  const calls = { fetch: [], alerts: [], written: null, cache: new Map() };
  const respond = (url, options) => {
    calls.fetch.push({ url, options });
    return answer ? answer(url, options) : reply(200, { success: true, gender: 'Female', confidence: 99, remainingRequests: 10 });
  };
  const range = {
    getValues: () => values, getColumn: () => 1, getNumColumns: () => values[0].length, getNumRows: () => values.length, getRow: () => 2,
    getSheet: () => ({ getRange: (row, column, rows, columns) => ({ setValues: (v) => { calls.written = { row, column, rows, columns, v }; } }) }),
  };
  const ui = { ButtonSet: { OK: 'OK', OK_CANCEL: 'OK_CANCEL' }, Button: { OK: 'OK' }, alert: (...a) => { calls.alerts.push(a); return confirm; } };
  const sandbox = {
    JSON, String, Error,
    UrlFetchApp: { fetch: respond, fetchAll: (requests) => requests.map((r) => respond(r.url, r)) },
    PropertiesService: { getUserProperties: () => ({ getProperty: () => key, setProperty: () => {} }) },
    CacheService: { getUserCache: () => ({ get: (k) => (calls.cache.has(k) ? calls.cache.get(k) : null), put: (k, v) => calls.cache.set(k, v) }) },
    SpreadsheetApp: { getUi: () => ui, getActiveRange: () => range },
  };
  vm.createContext(sandbox);
  vm.runInContext(source, sandbox);
  return { sandbox, calls };
}

test('fill writes a value and confidence beside each name and skips empty cells', () => {
  const { sandbox, calls } = load();
  sandbox.fillGender();
  assert.equal(calls.fetch.length, 2);
  assert.equal(calls.fetch[0].url, 'https://api.genderrecognition.com/v1/voice-gender-recognition/api/name');
  assert.equal(calls.fetch[0].options.headers.apiKey, 'k');
  assert.deepEqual(JSON.parse(calls.fetch[0].options.payload), { firstName: 'Maria' });
  assert.equal(calls.written.column, 2);
  assert.equal(calls.written.row, 2);
  assert.deepEqual(JSON.parse(JSON.stringify(calls.written.v)), [['Female', 99], ['', ''], ['Female', 99]]);
});

test('a second column is sent as the last name', () => {
  const { sandbox, calls } = load({ values: [['Alex', 'Morgan']] });
  sandbox.fillAge();
  assert.deepEqual(JSON.parse(calls.fetch[0].options.payload), { firstName: 'Alex', lastName: 'Morgan' });
  assert.ok(calls.fetch[0].url.endsWith('/api/age'));
  assert.equal(calls.written.column, 3);
});

test('nothing is sent when the user cancels or no key is saved', () => {
  const cancelled = load({ confirm: 'CANCEL' });
  cancelled.sandbox.fillGender();
  assert.equal(cancelled.calls.fetch.length, 0);
  const noKey = load({ key: '' });
  noKey.sandbox.fillGender();
  assert.equal(noKey.calls.fetch.length, 0);
  assert.equal(noKey.calls.written, null);
});

test('a 402 stops the run and says so', () => {
  const { sandbox, calls } = load({ answer: () => reply(402, { error: 'Quota exceeded', code: 'QUOTA_EXCEEDED' }) });
  sandbox.fillGender();
  const last = calls.alerts[calls.alerts.length - 1];
  assert.match(last[0], /Stopped after 0 names/);
  assert.match(last[1], /enough credits/);
});

test('custom function caches a result and reports a bad key', () => {
  const { sandbox, calls } = load();
  assert.equal(sandbox.GENDER_BY_NAME('Maria'), 'Female');
  assert.equal(sandbox.GENDER_BY_NAME(' maria '), 'Female');
  assert.equal(calls.fetch.length, 1);
  assert.equal(sandbox.GENDER_BY_NAME(''), '');
  const bad = load({ answer: () => reply(401, { error: 'Invalid API key', code: 'INVALID_API_KEY' }) });
  assert.throws(() => bad.sandbox.GENDER_BY_NAME('Maria'), /not valid/);
});

test('age, ethnicity and language skip rows without a last name', () => {
  const { sandbox, calls } = load({ values: [['Alex', 'Morgan'], ['Maria', '']] });
  sandbox.fillAge();
  assert.equal(calls.fetch.length, 1);
  assert.equal(JSON.parse(JSON.stringify(calls.written.v))[1][0], 'Last name needed');
  const oneColumn = load({ values: [['Maria'], ['James']] });
  oneColumn.sandbox.fillLanguage();
  assert.equal(oneColumn.calls.fetch.length, 0);
  assert.throws(() => oneColumn.sandbox.AGE_BY_NAME('Maria'), /needs a last name/);
});
