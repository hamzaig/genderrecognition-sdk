/**
 * GenderRecognition.com for Google Sheets.
 * Adds a menu that fills gender, age, ethnicity or language for a column of names,
 * and custom functions such as =GENDER_BY_NAME(A2).
 * API documentation: https://www.genderrecognition.com/docs
 */

var BASE_URL = 'https://api.genderrecognition.com';
var KEY_PAGE = 'https://www.genderrecognition.com/key';
var KEY_PROPERTY = 'GENDERRECOGNITION_API_KEY';
var MAX_ROWS = 1000; // one run; Apps Script stops a run after six minutes
var BATCH = 20; // requests sent at the same time
var MAX_RUN_MS = 300000; // stop cleanly after five minutes
var CACHE_SECONDS = 21600; // custom function results are kept for six hours

var LOOKUPS = {
  gender: { path: '/v1/voice-gender-recognition/api/name', field: 'gender', title: 'Gender' },
  age: { path: '/v1/voice-gender-recognition/api/age', field: 'age', title: 'Age', needsLastName: true },
  ethnicity: { path: '/v1/voice-gender-recognition/api/ethnicity', field: 'ethnicity', title: 'Ethnicity', needsLastName: true },
  language: { path: '/v1/voice-gender-recognition/api/language', field: 'language', title: 'Language', needsLastName: true },
};

function onInstall(e) {
  onOpen(e);
}

function onOpen() {
  SpreadsheetApp.getUi()
    .createAddonMenu()
    .addItem('Fill gender for selected names', 'fillGender')
    .addItem('Fill age for selected names', 'fillAge')
    .addItem('Fill ethnicity for selected names', 'fillEthnicity')
    .addItem('Fill language for selected names', 'fillLanguage')
    .addSeparator()
    .addItem('Set API key', 'setApiKey')
    .addItem('Check credits', 'checkCredits')
    .addToUi();
}

function fillGender() { fillSelection_('gender'); }
function fillAge() { fillSelection_('age'); }
function fillEthnicity() { fillSelection_('ethnicity'); }
function fillLanguage() { fillSelection_('language'); }

function getApiKey_() {
  return PropertiesService.getUserProperties().getProperty(KEY_PROPERTY) || '';
}

function setApiKey() {
  var ui = SpreadsheetApp.getUi();
  var answer = ui.prompt('GenderRecognition API key', 'Paste your API key. Create a free key at ' + KEY_PAGE, ui.ButtonSet.OK_CANCEL);
  if (answer.getSelectedButton() !== ui.Button.OK) return;
  var key = String(answer.getResponseText() || '').trim();
  if (!key) return;
  var account = fetchAccount_(key);
  if (!account.ok) {
    ui.alert('That key was not accepted', account.message, ui.ButtonSet.OK);
    return;
  }
  PropertiesService.getUserProperties().setProperty(KEY_PROPERTY, key);
  ui.alert('API key saved', 'Credits left: ' + account.credits, ui.ButtonSet.OK);
}

function checkCredits() {
  var ui = SpreadsheetApp.getUi();
  var key = getApiKey_();
  if (!key) return ui.alert('No API key yet', 'Choose "Set API key" first.', ui.ButtonSet.OK);
  var account = fetchAccount_(key);
  ui.alert(account.ok ? 'Credits left: ' + account.credits : account.message);
}

/** Asks the API whether the key is valid. Uses no credits. */
function fetchAccount_(key) {
  var response = UrlFetchApp.fetch(BASE_URL + '/v1/account', { method: 'get', headers: { apiKey: key }, muteHttpExceptions: true });
  var parsed = parseResponse_(response);
  return parsed.ok ? { ok: true, credits: parsed.body.remainingRequests } : parsed;
}

/** Turns an API answer into { ok, body } or { ok: false, status, message }. */
function parseResponse_(response) {
  var status = response.getResponseCode();
  var body = {};
  try {
    body = JSON.parse(response.getContentText() || '{}');
  } catch (error) {
    body = {};
  }
  if (status >= 200 && status < 300) return { ok: true, status: status, body: body };
  var message = errorMessage_(status, body);
  return { ok: false, status: status, message: message };
}

function errorMessage_(status, body) {
  if (status === 401) return 'The API key is missing or not valid. Create or copy a key at ' + KEY_PAGE;
  if (status === 402) return 'The account does not have enough credits. Add credits at https://www.genderrecognition.com/pricing';
  var detail = body && body.error;
  if (detail && typeof detail === 'object') detail = detail.message || JSON.stringify(detail);
  return 'The API answered ' + status + (detail ? ': ' + detail : '');
}

function nameRequest_(kind, key, firstName, lastName) {
  var payload = { firstName: firstName };
  if (lastName) payload.lastName = lastName;
  return {
    url: BASE_URL + LOOKUPS[kind].path,
    method: 'post',
    contentType: 'application/json',
    headers: { apiKey: key },
    payload: JSON.stringify(payload),
    muteHttpExceptions: true,
  };
}

/**
 * Reads the selected rows as names. A one-column selection is first names; in a wider
 * selection the second column is the last name. Empty cells are skipped.
 */
function namesFromValues_(values) {
  var names = [];
  for (var row = 0; row < values.length; row++) {
    var first = String(values[row][0] == null ? '' : values[row][0]).trim();
    var last = values[row].length > 1 ? String(values[row][1] == null ? '' : values[row][1]).trim() : '';
    if (first) names.push({ row: row, firstName: first, lastName: last });
  }
  return names;
}

function count_(number, word) {
  return number + ' ' + word + (number === 1 ? '' : 's');
}

function fillSelection_(kind) {
  var ui = SpreadsheetApp.getUi();
  var key = getApiKey_();
  if (!key) return ui.alert('No API key yet', 'Choose "Set API key" first. A free key is at ' + KEY_PAGE, ui.ButtonSet.OK);

  var range = SpreadsheetApp.getActiveRange();
  if (!range) return ui.alert('Select the cells with the names first.');
  var names = namesFromValues_(range.getValues());
  if (!names.length) return ui.alert('The selection has no names.');
  if (names.length > MAX_ROWS) return ui.alert('Select at most ' + MAX_ROWS + ' names at a time. This selection has ' + names.length + '.');

  var lookup = LOOKUPS[kind];
  // The API needs a last name for age, ethnicity and language. Rows without one are not sent.
  var skipped = [];
  if (lookup.needsLastName) {
    skipped = names.filter(function (name) { return !name.lastName; });
    names = names.filter(function (name) { return name.lastName; });
    if (!names.length) {
      return ui.alert(
        lookup.title + ' needs a last name',
        'Select two columns: first names, then last names. Only "Fill gender" works with first names alone.',
        ui.ButtonSet.OK
      );
    }
  }
  var outputColumn = range.getColumn() + range.getNumColumns();
  var confirm = ui.alert(
    'Fill ' + lookup.title.toLowerCase() + ' for ' + count_(names.length, 'name') + '?',
    'This uses ' + count_(names.length, 'credit') + ' (1 per name) and writes the result and its confidence into the two columns to the right of the selection, replacing what is there.',
    ui.ButtonSet.OK_CANCEL
  );
  if (confirm !== ui.Button.OK) return;

  var sheet = range.getSheet();
  var missingColumns = outputColumn + 1 - sheet.getMaxColumns();
  if (missingColumns > 0) sheet.insertColumnsAfter(sheet.getMaxColumns(), missingColumns);
  var output = [];
  for (var i = 0; i < range.getNumRows(); i++) output.push(['', '']);
  for (var s = 0; s < skipped.length; s++) output[skipped[s].row] = ['Last name needed', ''];
  sheet.getRange(range.getRow(), outputColumn, output.length, 2).setValues(output);
  var started = Date.now();
  var done = 0;
  var stopped = '';
  for (var start = 0; start < names.length && !stopped; start += BATCH) {
    if (Date.now() - started > MAX_RUN_MS) {
      stopped = 'This run took too long. Select the names that are still empty and run it again.';
      break;
    }
    var batch = names.slice(start, start + BATCH);
    var responses;
    try {
      responses = UrlFetchApp.fetchAll(batch.map(function (name) { return nameRequest_(kind, key, name.firstName, name.lastName); }));
    } catch (error) {
      stopped = 'The API could not be reached. Select the names that are still empty and run it again.';
      break;
    }
    for (var j = 0; j < responses.length; j++) {
      var parsed = parseResponse_(responses[j]);
      if (parsed.ok) {
        output[batch[j].row] = [parsed.body[lookup.field], parsed.body.confidence];
        done++;
      } else if (parsed.status === 401 || parsed.status === 402) {
        stopped = parsed.message;
      } else {
        output[batch[j].row] = ['Error: ' + parsed.message, ''];
      }
    }
    // Written after each batch, so paid results are in the sheet even if a later batch fails.
    var firstRow = batch[0].row;
    var rows = output.slice(firstRow, batch[batch.length - 1].row + 1);
    sheet.getRange(range.getRow() + firstRow, outputColumn, rows.length, 2).setValues(rows);
    SpreadsheetApp.flush();
  }
  ui.alert(stopped ? 'Stopped after ' + count_(done, 'name') : 'Done', stopped || count_(done, 'name') + ' filled.' + (skipped.length ? ' ' + skipped.length + ' skipped: no last name.' : ''), ui.ButtonSet.OK);
}

/** Shared by the custom functions. Results are cached so a recalculation does not use credits again. */
function lookupName_(kind, firstName, lastName) {
  var first = String(firstName == null ? '' : firstName).trim();
  var last = String(lastName == null ? '' : lastName).trim();
  if (!first) return '';
  if (LOOKUPS[kind].needsLastName && !last) {
    throw new Error(LOOKUPS[kind].title + ' needs a last name too, for example =' + kind.toUpperCase() + '_BY_NAME(A2, B2)');
  }
  var key = getApiKey_();
  if (!key) throw new Error('Set your API key first: Extensions > GenderRecognition > Set API key');
  var cache = CacheService.getUserCache();
  var cacheKey = [kind, first.toLowerCase(), last.toLowerCase()].join('|').slice(0, 240);
  var cached = cache.get(cacheKey);
  if (cached !== null) return JSON.parse(cached);
  var request = nameRequest_(kind, key, first, last);
  var url = request.url;
  delete request.url;
  var parsed = parseResponse_(UrlFetchApp.fetch(url, request));
  if (!parsed.ok) throw new Error(parsed.message);
  var value = parsed.body[LOOKUPS[kind].field];
  cache.put(cacheKey, JSON.stringify(value), CACHE_SECONDS);
  return value;
}

/**
 * Predicts the likely gender of a name. Uses 1 credit the first time a name is looked up.
 * @param {string} firstName The first name.
 * @param {string} lastName Optional. The last name.
 * @return The likely gender.
 * @customfunction
 */
function GENDER_BY_NAME(firstName, lastName) {
  return lookupName_('gender', firstName, lastName);
}

/**
 * Estimates the likely age of a person with a name. Uses 1 credit the first time a name is looked up.
 * @param {string} firstName The first name.
 * @param {string} lastName The last name.
 * @return The likely age.
 * @customfunction
 */
function AGE_BY_NAME(firstName, lastName) {
  return lookupName_('age', firstName, lastName);
}

/**
 * Estimates the likely ethnicity for a name. Uses 1 credit the first time a name is looked up.
 * @param {string} firstName The first name.
 * @param {string} lastName The last name.
 * @return The likely ethnicity.
 * @customfunction
 */
function ETHNICITY_BY_NAME(firstName, lastName) {
  return lookupName_('ethnicity', firstName, lastName);
}

/**
 * Estimates the language a name comes from. Uses 1 credit the first time a name is looked up.
 * @param {string} firstName The first name.
 * @param {string} lastName The last name.
 * @return The likely language.
 * @customfunction
 */
function LANGUAGE_BY_NAME(firstName, lastName) {
  return lookupName_('language', firstName, lastName);
}
