'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const zapier = require('zapier-platform-core');

const App = require('../index');
const { fileNameOf } = require('../lib');

const appTester = zapier.createAppTester(App);

test('every action has a label, a description, a sample and input fields', () => {
  const creates = Object.values(App.creates);
  assert.equal(creates.length, 12);
  for (const create of creates) {
    assert.ok(create.display.label && create.display.description.endsWith('.'), create.key);
    assert.equal(create.operation.sample.success, true, create.key);
    assert.ok(create.operation.inputFields.length >= 1, create.key);
  }
});

test('a file name comes from the header, then the URL, then the default', () => {
  const headers = (value) => ({ get: () => value });
  assert.equal(fileNameOf('https://x.test/a', headers('attachment; filename="call.mp3"'), 'audio.wav'), 'call.mp3');
  assert.equal(fileNameOf('https://x.test/files/voice%20note.m4a?sig=1', headers(''), 'audio.wav'), 'voice note.m4a');
  assert.equal(fileNameOf('https://x.test/download/123', headers(''), 'audio.wav'), 'audio.wav');
});

// Calls the live API with a key that does not exist; no credits are involved.
test('a wrong API key fails the connection test with a clear message', { skip: process.env.GVR_OFFLINE === '1' }, async () => {
  await assert.rejects(
    appTester(App.authentication.test, { authData: { api_key: 'not-a-real-key' } }),
    /API key is not valid/,
  );
});
