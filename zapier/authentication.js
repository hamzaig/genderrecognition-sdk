'use strict';

const { BASE_URL } = require('./lib');

module.exports = {
  type: 'custom',
  fields: [
    {
      key: 'api_key',
      label: 'API Key',
      type: 'password',
      required: true,
      helpText:
        'Create a free API key on the [API key page](https://www.genderrecognition.com/key) and paste it here. A new account gets 300 free credits.',
    },
  ],
  // Checks the key and reads the balance. It costs no credits.
  test: { method: 'GET', url: `${BASE_URL}/v1/account` },
  // Tells two connected accounts apart without showing the key.
  connectionLabel: (z, bundle) => `API key ending in ${String(bundle.authData.api_key || '').slice(-4)}`,
};
