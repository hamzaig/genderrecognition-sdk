// Uploads the sections in ./src to a private Make custom app.
//   node upload.mjs                              dry run: prints the plan, calls nothing
//   node --env-file=.env.local upload.mjs --live creates or updates the app
// .env.local (git-ignored) holds MAKE_API_KEY (scopes sdk-apps:read and sdk-apps:write) and
// MAKE_ZONE (for example us2.make.com). The script never prints the key and never publishes the app.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';

const here = (file) => new URL(file, import.meta.url);
const read = (file) => readFileSync(here(file), 'utf8');
const modules = JSON.parse(read('./modules.json'));
const SECTIONS = ['api', 'expect', 'interface', 'samples'];
const APP = {
  name: 'genderrecognition',
  label: 'GenderRecognition',
  description:
    'Predict gender, age, ethnicity and language from a name, and gender, age, emotion, deepfake likelihood and more from a voice recording or a photo.',
  theme: '#b5d54d',
  language: 'en',
  audience: 'global',
};
const ACTION = 4; // Make's module type id for an action
const live = process.argv.includes('--live');
const statePath = here('./.makeapp.json');
const state = existsSync(statePath) ? JSON.parse(readFileSync(statePath, 'utf8')) : { modules: [] };
const save = () => writeFileSync(statePath, JSON.stringify(state, null, 2) + '\n');

if (!live) {
  console.log(
    `dry run: would ${state.app ? 'update' : 'create'} the private app "${APP.label}", 1 connection and ${modules.length} modules:`,
  );
  for (const m of modules) console.log(`  ${m.name}: ${m.label}`);
  process.exit(0);
}

const { MAKE_API_KEY, MAKE_ZONE } = process.env;
if (!MAKE_API_KEY || !/^[a-z0-9.-]+\.make\.com$/.test(MAKE_ZONE || '')) {
  console.error('Set MAKE_API_KEY and MAKE_ZONE (for example us2.make.com) in .env.local');
  process.exit(2);
}
const { Make } = await import('@makehq/sdk');
const make = new Make(MAKE_API_KEY, MAKE_ZONE);

const same = (a, b) => {
  try {
    return JSON.stringify(JSON.parse(a)) === JSON.stringify(JSON.parse(b));
  } catch {
    return a === b;
  }
};
const put = async (what, set, get, source) => {
  await set(source);
  const back = await get();
  if (!same(typeof back === 'string' ? back : JSON.stringify(back), source)) throw new Error(`readback of ${what} differs`);
  console.log(`  ok ${what}`);
};

try {
  const me = await make.users.me();
  console.log(`signed in to Make (user id ${me.id})`);

  if (!state.app) {
    const created = await make.sdk.apps.create({ ...APP, private: true });
    state.app = { name: created.name, version: created.version };
    save();
    console.log(`created app ${created.name} v${created.version}`);
  }
  const { name, version } = state.app;
  const full = await make.sdk.apps.get(name, version);
  if (full.public !== false) throw new Error('the app is not private; stopping');

  await put(
    'base',
    (s) => make.sdk.apps.setSection(name, version, 'base', s),
    () => make.sdk.apps.getSection(name, version, 'base'),
    read('./src/base.imljson'),
  );

  if (!state.connection) {
    const connection = await make.sdk.connections.create(name, { type: 'basic', label: 'GenderRecognition API key' });
    state.connection = connection.name;
    save();
    console.log(`created connection ${connection.name}`);
  }
  for (const section of ['api', 'parameters']) {
    await put(
      `connection/${section}`,
      (s) => make.sdk.connections.setSection(state.connection, section, s),
      () => make.sdk.connections.getSection(state.connection, section),
      read(`./src/connection/${section}.imljson`),
    );
  }

  for (const m of modules) {
    if (!state.modules.includes(m.name)) {
      await make.sdk.modules.create(name, version, {
        name: m.name,
        typeId: ACTION,
        label: m.label,
        description: m.description,
        moduleInitMode: 'blank',
      });
      state.modules.push(m.name);
      save();
    }
    await make.sdk.modules.update(name, version, m.name, {
      label: m.label,
      description: m.description,
      connection: state.connection,
    });
    for (const section of SECTIONS) {
      await put(
        `${m.name}/${section}`,
        (s) => make.sdk.modules.setSection(name, version, m.name, section, s),
        () => make.sdk.modules.getSection(name, version, m.name, section),
        read(`./src/modules/${m.name}/${section}.imljson`),
      );
    }
  }
  console.log(`done: app ${name} v${version}, ${modules.length} modules, still private`);
} catch (error) {
  console.error('FAILED:', String(error && error.message).slice(0, 400));
  process.exit(1);
}
