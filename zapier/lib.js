'use strict';

const FormData = require('form-data');

const BASE_URL = 'https://api.genderrecognition.com';

// The file name tells the API what kind of file it is, so one is always sent.
const fileNameOf = (url, headers, fallback) => {
  const disposition = (headers && headers.get && headers.get('content-disposition')) || '';
  const named = /filename\*?=(?:UTF-8'')?"?([^";]+)"?/i.exec(disposition);
  if (named) return decodeURIComponent(named[1]);
  try {
    const last = new URL(url).pathname.split('/').filter(Boolean).pop() || '';
    if (/\.[a-z0-9]{2,5}$/i.test(last)) return decodeURIComponent(last);
  } catch (error) {
    // Not a URL: fall through to the default name.
  }
  return fallback;
};

// Zapier hands a file field over as a URL. This downloads it and adds it to the form.
const addFile = async (z, form, field, source, fallbackName) => {
  const response = await z.request({ url: source, raw: true, skipThrowForStatus: true });
  if (response.status >= 400) {
    throw new z.errors.Error(`The file for "${field}" could not be downloaded (HTTP ${response.status}).`, 'FileDownloadError', response.status);
  }
  const data = await response.buffer();
  const contentType = (response.headers.get('content-type') || '').split(';')[0] || undefined;
  form.append(field, data, { filename: fileNameOf(source, response.headers, fallbackName), contentType });
};

const postJson = async (z, path, body) => {
  const response = await z.request({ method: 'POST', url: `${BASE_URL}${path}`, body });
  return response.data;
};

// `files` maps a form field of the API to the input field that holds its file.
const postFiles = async (z, bundle, path, files, fallbackName) => {
  const form = new FormData();
  for (const [field, inputKey] of Object.entries(files)) {
    await addFile(z, form, field, bundle.inputData[inputKey], fallbackName);
  }
  const response = await z.request({ method: 'POST', url: `${BASE_URL}${path}`, body: form, headers: form.getHeaders() });
  return response.data;
};

module.exports = { BASE_URL, fileNameOf, postJson, postFiles };
