'use strict';

const authentication = require('./authentication');
const creates = require('./creates');
const { BASE_URL } = require('./lib');

// The key goes in the `apiKey` header, and only to the GenderRecognition API: file downloads
// from other hosts never see it.
const addApiKey = (request, z, bundle) => {
  if (bundle.authData.api_key && String(request.url).startsWith(BASE_URL)) {
    request.headers = { ...request.headers, apiKey: bundle.authData.api_key };
  }
  return request;
};

const messageOf = (response) => {
  const data = response.data || {};
  if (typeof data.error === 'string') return data.error;
  return (data.error && (data.error.message || data.error.detailedMessage)) || data.message || `Request failed with HTTP ${response.status}`;
};

const handleErrors = (response, z) => {
  if (response.status === 401 && String(response.request.url).startsWith(BASE_URL)) {
    throw new z.errors.Error('The API key is not valid. Create a new one at https://www.genderrecognition.com/key and reconnect.', 'AuthenticationError', 401);
  }
  if (response.status === 402 && String(response.request.url).startsWith(BASE_URL)) {
    throw new z.errors.Error('This account is out of credits. Add credits at https://www.genderrecognition.com/pricing.', 'QuotaExceeded', 402);
  }
  if (response.status >= 400 && !response.skipThrowForStatus) {
    throw new z.errors.Error(messageOf(response), 'ApiError', response.status);
  }
  return response;
};

module.exports = {
  version: require('./package.json').version,
  platformVersion: require('zapier-platform-core').version,
  flags: { cleanInputData: false },
  authentication,
  beforeRequest: [addApiKey],
  afterResponse: [handleErrors],
  triggers: {},
  searches: {},
  creates: Object.fromEntries(creates.map((create) => [create.key, create])),
};
