'use strict';
// Writes the Make custom app sections in ./src from the Zapier action definitions,
// so both integrations describe the API the same way. Run: node generate.cjs
const fs = require('fs');
const path = require('path');
const creates = require('../zapier/creates.js');

const BASE_URL = 'https://api.genderrecognition.com';
const KEY_PAGE = 'https://www.genderrecognition.com/key';
const out = path.join(__dirname, 'src');
const write = (file, value) => {
  fs.mkdirSync(path.dirname(path.join(out, file)), { recursive: true });
  fs.writeFileSync(path.join(out, file), JSON.stringify(value, null, 2) + '\n');
};
const camel = (s) => s.replace(/_(\w)/g, (_, c) => c.toUpperCase());
const title = (s) => s.replace(/_/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase());

const PATHS = {
  name_gender: '/v1/voice-gender-recognition/api/name',
  name_age: '/v1/voice-gender-recognition/api/age',
  name_ethnicity: '/v1/voice-gender-recognition/api/ethnicity',
  name_language: '/v1/voice-gender-recognition/api/language',
  voice_age: '/v1/voice-age/api',
  voice_deepfake: '/v1/deep-voice-fake/api',
  voice_emotion: '/v1/speech-emotion/api',
  audio_quality: '/v1/audio/quality/api',
  speaker_verification: '/v1/speaker-verification/api',
  image_gender: '/v1/image-gender/api',
  image_age: '/v1/image-gender/api/age',
};
const VOICE_MODELS = [
  { label: 'Standard', value: '/v1/voice-gender-recognition/api' },
  { label: 'V2: whole clip', value: '/v1/voice-gender-recognition/api/v2' },
  { label: 'V3: speaker aware, for calls and interviews (10 credits)', value: '/v1/voice-gender-recognition/api/v3' },
];

const interfaceOf = (sample) => Object.entries(sample).map(([name, value]) => {
  const label = name === 'remainingRequests' ? 'Credits Left' : title(name);
  if (Array.isArray(value)) {
    const first = value[0];
    return first && typeof first === 'object'
      ? { name, type: 'array', label, spec: { type: 'collection', spec: interfaceOf(first) } }
      : { name, type: 'array', label };
  }
  if (value && typeof value === 'object') return { name, type: 'collection', label, spec: interfaceOf(value) };
  if (typeof value === 'boolean') return { name, type: 'boolean', label };
  if (typeof value === 'number') return { name, type: 'number', label };
  return { name, type: 'text', label };
});

const fileParams = (prefix, label, kind, semantic) => [
  { name: `${prefix}Name`, type: 'text', label: `${label}: File Name`, required: true, ...(semantic ? { semantic: 'file:name' } : {}), help: kind === 'image' ? 'For example `photo.jpg`.' : 'For example `recording.wav`.' },
  { name: `${prefix}Data`, type: 'buffer', label: `${label}: Data`, required: true, ...(semantic ? { semantic: 'file:data' } : {}), help: kind === 'image' ? 'The image file (JPG, PNG or WEBP).' : 'The audio file (WAV, MP3, M4A, OGG, FLAC, AAC or WEBM).' },
];
const filePart = (prefix) => ({ value: `{{parameters.${prefix}Data}}`, options: { filename: `{{parameters.${prefix}Name}}` } });

const modules = [];
for (const c of creates) {
  const m = { name: camel(c.key), label: c.display.label, description: c.display.description, samples: c.operation.sample };
  if (c.key.startsWith('name_')) {
    m.expect = [
      { name: 'firstName', type: 'text', label: 'First Name', required: true, help: 'The first name to check, for example `Alex`.' },
      c.key === 'name_gender'
        ? { name: 'lastName', type: 'text', label: 'Last Name', help: 'Optional. A last name can make the result more accurate.' }
        : { name: 'lastName', type: 'text', label: 'Last Name', required: true, help: 'The last name, for example `Morgan`.' },
    ];
    m.api = { url: PATHS[c.key], method: 'POST', body: { firstName: '{{parameters.firstName}}', lastName: '{{parameters.lastName}}' }, response: { output: '{{body}}' } };
  } else if (c.key === 'speaker_verification') {
    m.expect = [...fileParams('reference', 'Reference Audio', 'audio', true), ...fileParams('candidate', 'Audio to Compare', 'audio', false)];
    m.api = { url: PATHS[c.key], method: 'POST', type: 'multipart/form-data', body: { reference: filePart('reference'), candidate: filePart('candidate') }, response: { output: '{{body}}' } };
  } else {
    const kind = c.key.startsWith('image_') ? 'image' : 'audio';
    m.expect = fileParams('file', kind === 'image' ? 'Image' : 'Audio', kind, true);
    let url = PATHS[c.key];
    if (c.key === 'voice_gender') {
      m.expect.push({ name: 'model', type: 'select', label: 'Model', required: true, default: VOICE_MODELS[0].value, options: VOICE_MODELS, help: 'Leave as Standard unless the recording has more than one speaker.' });
      url = '{{parameters.model}}';
    }
    m.api = { url, method: 'POST', type: 'multipart/form-data', body: { file: filePart('file') }, response: { output: '{{body}}' } };
  }
  if (!m.api.url) throw new Error(`no path for ${c.key}`);
  modules.push(m);
}
modules.push({
  name: 'voiceGenderFromUrl', label: 'Get Gender by Voice From a URL',
  description: 'Detects the gender of the speaker in a recording at a public link. Uses 5 credits.',
  expect: [{ name: 'url', type: 'url', label: 'Audio URL', required: true, help: 'A public link to the recording.' }],
  api: { url: '/v1/voice-gender-recognition/api/url', method: 'POST', body: { url: '{{parameters.url}}' }, response: { output: '{{body}}' } },
  samples: { success: true, gender: 'female', confidence: 92, remainingRequests: 295 },
});

const errors = {
  '401': { type: 'ConnectionError', message: '[401] The API key is missing or not valid. Create or copy a key at ' + KEY_PAGE },
  '402': { type: 'RuntimeError', message: '[402] The account does not have enough credits for this call. Add credits at https://www.genderrecognition.com/pricing' },
  message: '[{{statusCode}}] {{ifempty(body.error.message, body.error)}}',
};
write('base.imljson', {
  baseUrl: BASE_URL,
  headers: { apiKey: '{{connection.apiKey}}' },
  response: { error: errors },
  log: { sanitize: ['request.headers.apiKey'] },
});
write('connection/api.imljson', {
  url: BASE_URL + '/v1/account',
  method: 'GET',
  headers: { apiKey: '{{parameters.apiKey}}' },
  response: { error: errors },
  log: { sanitize: ['request.headers.apiKey'] },
});
write('connection/parameters.imljson', [
  { name: 'apiKey', type: 'password', label: 'API Key', required: true, editable: true, help: 'Your GenderRecognition.com API key. Create a free key at ' + KEY_PAGE },
]);
for (const m of modules) {
  write(`modules/${m.name}/api.imljson`, m.api);
  write(`modules/${m.name}/expect.imljson`, m.expect);
  write(`modules/${m.name}/interface.imljson`, interfaceOf(m.samples));
  write(`modules/${m.name}/samples.imljson`, m.samples);
}
fs.writeFileSync(path.join(__dirname, 'modules.json'), JSON.stringify(modules.map(({ name, label, description }) => ({ name, label, description })), null, 2) + '\n');
console.log(`wrote ${modules.length} modules`);
