// Updates the App Store listing through the App Store Connect API.
// MODE=plan only reads and prints what it would change. MODE=apply writes.
// It submits for review only when SUBMIT_BUILD names a build number (apply mode).
import crypto from 'node:crypto';
import fs from 'node:fs';

const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, BUNDLE_ID = 'com.belevate.littlemenace', MODE = 'plan', NEW_VERSION = '', SUBMIT_BUILD = '', SUBMIT_EVENT = '' } = process.env;
const APPLY = MODE === 'apply';
const HOST = 'https://api.appstoreconnect.apple.com';

const EN = {
  subtitle: 'Virtual Pet & Cozy Mini Games',
  keywords: 'gremlin,cute,kawaii,monster,creature,dress up,care,feed,widget,offline,cat,kitty,animal,digital',
  promotionalText: "Winter is here: it snows in your gremlin's room until 6 January, and your first visit brings a free Bobble Hat.",
  whatsNew: 'Leave it alone too long and it holds a grudge: tap the IGNORED stamp to share the receipt. Also fixed: overlapping text on small screens and with large text.',
  description: fs.readFileSync(new URL('../docs/store-description.txt', import.meta.url), 'utf8').trim(),
};
const MX = { ...EN, keywords: 'chibi,fluffy,friend,buddy,critter,cuddle,adopt,squishy,blob,tiny,funny,silly,toy,retro,90s,y2k' };
// Translated listings; fr-CA reuses French. No en-GB/en-AU/en-CA: the name is taken there by another
// developer, and those stores show the en-US listing anyway.
const LOCALES = JSON.parse(fs.readFileSync(new URL('../docs/store-locales.json', import.meta.url), 'utf8'));
const ENEVENT = { name: 'Snow Day at Little Menace', shortDescription: 'Snow falls. A free hat awaits.', longDescription: 'Visit by 6 January for snow, cold opinions and a free Bobble Hat to keep.' };
LOCALES['fr-CA'] = LOCALES['fr-FR'];
const URLS = { supportUrl: 'https://littlemenace.fun/support', marketingUrl: 'https://littlemenace.fun' };

const EVENT = {
  referenceName: 'Winter 2026 (app link)',
  // The first copy linked to the website, and a published event's link can't change.
  // It ends early once this one is approved.
  replaces: 'Winter 2026',
  name: 'Snow Day at Little Menace',
  shortDescription: 'Snow falls. A free hat awaits.',
  longDescription: 'Visit by 6 January for snow, cold opinions and a free Bobble Hat to keep.',
  end: '2027-01-06T23:59:00Z',
  deepLink: 'littlemenace://winter',
  card: 'docs/app-store-assets/winter-event/card-1920x1080.jpg',
  details: 'docs/app-store-assets/winter-event/details-1080x1920.jpg',
};
const LINK_SINCE = '1.0.6'; // first version that registers littlemenace://

const b64 = (x) => Buffer.from(x).toString('base64url');
function token() {
  const now = Math.floor(Date.now() / 1000);
  const head = b64(JSON.stringify({ alg: 'ES256', kid: ASC_KEY_ID, typ: 'JWT' }));
  const body = b64(JSON.stringify({ iss: ASC_ISSUER_ID, iat: now, exp: now + 1100, aud: 'appstoreconnect-v1' }));
  const sig = crypto.sign('sha256', Buffer.from(`${head}.${body}`), { key: ASC_KEY_P8, dsaEncoding: 'ieee-p1363' });
  return `${head}.${body}.${b64(sig)}`;
}

async function api(method, path, data) {
  const r = await fetch(HOST + path, {
    method,
    headers: { Authorization: `Bearer ${token()}`, 'Content-Type': 'application/json' },
    body: data ? JSON.stringify({ data }) : undefined,
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`${method} ${path} → ${r.status}\n${t.slice(0, 1500)}`);
  return t ? JSON.parse(t) : {};
}
// Writes go through here so plan mode only prints them.
async function write(what, method, path, data) {
  if (!APPLY) { console.log(`  would ${what}`); return null; }
  const r = await api(method, path, data);
  console.log(`  done: ${what}`);
  return r;
}

let failures = 0;
async function step(name, fn) {
  console.log(`\n== ${name}`);
  try { await fn(); } catch (e) { failures++; console.log(`  FAILED: ${e.message}`); }
}

// Sets fields on the localization for `locale`, creating it when missing.
async function upsertLoc(listPath, type, parentRel, parentType, parentId, locale, attrs) {
  const locs = (await api('GET', listPath)).data;
  const loc = locs.find((l) => l.attributes.locale === locale);
  if (loc) {
    const changed = Object.keys(attrs).filter((k) => loc.attributes[k] !== attrs[k]);
    if (!changed.length) return console.log(`  ${locale}: already up to date`);
    return write(`update ${locale} ${changed.join(', ')}`, 'PATCH', `/v1/${type}/${loc.id}`,
      { type, id: loc.id, attributes: Object.fromEntries(changed.map((k) => [k, attrs[k]])) });
  }
  return write(`create ${locale} (${Object.keys(attrs).join(', ')})`, 'POST', `/v1/${type}`,
    { type, attributes: { locale, ...attrs }, relationships: { [parentRel]: { data: { type: parentType, id: parentId } } } });
}

async function upload(locId, assetType, file) {
  const bytes = fs.readFileSync(file);
  const made = await write(`upload ${assetType} ${file}`, 'POST', '/v1/appEventScreenshots', {
    type: 'appEventScreenshots',
    attributes: { fileName: file.split('/').pop(), fileSize: bytes.length, appEventAssetType: assetType },
    relationships: { appEventLocalization: { data: { type: 'appEventLocalizations', id: locId } } },
  });
  if (!made) return;
  for (const op of made.data.attributes.uploadOperations) {
    const headers = Object.fromEntries(op.requestHeaders.map((h) => [h.name, h.value]));
    const r = await fetch(op.url, { method: op.method, headers, body: bytes.subarray(op.offset, op.offset + op.length) });
    if (!r.ok) throw new Error(`upload part → ${r.status}`);
  }
  await api('PATCH', `/v1/appEventScreenshots/${made.data.id}`, {
    type: 'appEventScreenshots', id: made.data.id,
    attributes: { uploaded: true },
  });
}

const EDITABLE = ['PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY'];
console.log(`Mode: ${APPLY ? 'APPLY (writes)' : 'plan (read only)'}`);

const app = (await api('GET', `/v1/apps?filter[bundleId]=${BUNDLE_ID}`)).data[0];
if (!app) throw new Error(`No app with bundle id ${BUNDLE_ID}`);
const versions = (await api('GET', `/v1/apps/${app.id}/appStoreVersions?filter[platform]=IOS&limit=10`)).data;
console.log('Versions:');
for (const v of versions) console.log(`  ${v.attributes.versionString}: ${v.attributes.appStoreState}`);
let editable = versions.find((v) => EDITABLE.includes(v.attributes.appStoreState));
const live = versions.find((v) => v.attributes.appStoreState === 'READY_FOR_SALE');
const recent = [live].filter(Boolean);
if (!editable && NEW_VERSION) {
  await step(`Create version ${NEW_VERSION}`, async () => {
    const made = await write(`create version ${NEW_VERSION}`, 'POST', '/v1/appStoreVersions', {
      type: 'appStoreVersions', attributes: { platform: 'IOS', versionString: NEW_VERSION, releaseType: 'AFTER_APPROVAL' },
      relationships: { app: { data: { type: 'apps', id: app.id } } },
    });
    editable = made?.data;
  });
}

await step('Promotional text (can change on any version)', async () => {
  for (const v of recent) {
    console.log(` ${v.attributes.versionString}`);
    try {
      await upsertLoc(`/v1/appStoreVersions/${v.id}/appStoreVersionLocalizations`, 'appStoreVersionLocalizations',
        'appStoreVersion', 'appStoreVersions', v.id, 'en-US', { promotionalText: EN.promotionalText });
    } catch (e) { console.log(`  skipped: ${e.message.split('\n')[0]}`); }
  }
});

if (editable) {
  await step(`Version ${editable.attributes.versionString}: description, keywords, promo (en-US, es-MX)`, async () => {
    const list = `/v1/appStoreVersions/${editable.id}/appStoreVersionLocalizations`;
    const { subtitle: _a, ...en } = EN; const { subtitle: _b, ...mx } = MX;
    await upsertLoc(list, 'appStoreVersionLocalizations', 'appStoreVersion', 'appStoreVersions', editable.id, 'en-US', en);
    await upsertLoc(list, 'appStoreVersionLocalizations', 'appStoreVersion', 'appStoreVersions', editable.id, 'es-MX', { ...mx, ...URLS });
    for (const [locale, t] of Object.entries(LOCALES)) {
      const { subtitle: _s, event: _e, ...fields } = t;
      await upsertLoc(list, 'appStoreVersionLocalizations', 'appStoreVersion', 'appStoreVersions', editable.id, locale, { ...fields, ...URLS });
    }
  });
  await step('App info: subtitle (en-US), Spanish (Mexico) listing', async () => {
    const infos = (await api('GET', `/v1/apps/${app.id}/appInfos`)).data;
    const info = infos.find((i) => EDITABLE.includes(i.attributes.appStoreState ?? i.attributes.state)) ?? infos[0];
    const list = `/v1/appInfos/${info.id}/appInfoLocalizations`;
    const enLoc = (await api('GET', list)).data.find((l) => l.attributes.locale === 'en-US');
    await upsertLoc(list, 'appInfoLocalizations', 'appInfo', 'appInfos', info.id, 'en-US', { subtitle: EN.subtitle });
    await upsertLoc(list, 'appInfoLocalizations', 'appInfo', 'appInfos', info.id, 'es-MX', {
      name: enLoc.attributes.name, subtitle: MX.subtitle, privacyPolicyUrl: enLoc.attributes.privacyPolicyUrl,
    });
    for (const [locale, t] of Object.entries(LOCALES)) {
      await upsertLoc(list, 'appInfoLocalizations', 'appInfo', 'appInfos', info.id, locale, {
        name: enLoc.attributes.name, subtitle: t.subtitle, privacyPolicyUrl: enLoc.attributes.privacyPolicyUrl,
      });
    }
  });
} else {
  console.log('\nNo version is open for editing, so the subtitle, keywords, description and Spanish (Mexico) listing wait for the next version.');
}

await step('In-app event: Snow Day', async () => {
  const existing = (await api('GET', `/v1/apps/${app.id}/appEvents?limit=50`)).data
    .find((e) => e.attributes.referenceName === EVENT.referenceName);
  let id = existing?.id;
  const old = (await api('GET', `/v1/apps/${app.id}/appEvents?limit=50`)).data.find((e) => e.attributes.referenceName === EVENT.replaces);
  const ready = ['ACCEPTED', 'APPROVED', 'PUBLISHED'];
  if (old && existing && ready.includes(existing.attributes.eventState) && (old.attributes.territorySchedules ?? []).some((t) => new Date(t.eventEnd) > new Date(Date.now() + 3600e3))) {
    // End the old copy when the new one starts, so the store shows one Snow Day.
    const start = existing.attributes.territorySchedules?.[0]?.eventStart;
    const end = new Date(Math.max(Date.now() + 2 * 3600e3, start ? Date.parse(start) : 0)).toISOString();
    await write(`end "${EVENT.replaces}" at ${end}`, 'PATCH', `/v1/appEvents/${old.id}`, { type: 'appEvents', id: old.id, attributes: {
      territorySchedules: old.attributes.territorySchedules.map((t) => ({ ...t, eventEnd: end })) } });
  } else if (old) console.log(`  "${EVENT.replaces}" stays until "${EVENT.referenceName}" is approved (now ${existing?.attributes.eventState ?? 'not created'})`);
  if (existing) console.log(`  exists (${existing.attributes.eventState}), deep link ${existing.attributes.deepLink}`);
  if (existing && existing.attributes.eventState !== 'DRAFT' && existing.attributes.deepLink !== EVENT.deepLink) {
    // The app link only works once a build that registers it (1.0.6) is live.
    const ok = live && live.attributes.versionString.localeCompare(LINK_SINCE, undefined, { numeric: true }) >= 0;
    if (!ok) console.log(`  note: deep link stays ${existing.attributes.deepLink} until ${LINK_SINCE} is live`);
    else {
      await write(`switch deep link to ${EVENT.deepLink}`, 'PATCH', `/v1/appEvents/${existing.id}`,
        { type: 'appEvents', id: existing.id, attributes: { deepLink: EVENT.deepLink } });
      if (APPLY) console.log(`  event state now: ${(await api('GET', `/v1/appEvents/${existing.id}`)).data.attributes.eventState}`);
    }
  }
  if (existing?.attributes.eventState === 'DRAFT') {
    // Review needs a deep link and a start in the future; a draft keeps whatever it was created with.
    const sched = existing.attributes.territorySchedules ?? [];
    const stale = sched.some((t) => new Date(t.eventStart) < new Date(Date.now() + 30 * 60e3));
    if (stale || existing.attributes.deepLink !== EVENT.deepLink) {
      const start = new Date(Date.now() + 2 * 3600e3); start.setUTCMinutes(0, 0, 0);
      await write(`set deep link and move start to ${start.toISOString()}`, 'PATCH', `/v1/appEvents/${existing.id}`, {
        type: 'appEvents', id: existing.id, attributes: {
          deepLink: EVENT.deepLink,
          territorySchedules: sched.map((t) => ({ territories: t.territories, publishStart: start.toISOString(), eventStart: start.toISOString(), eventEnd: EVENT.end })),
        },
      });
    }
  }
  if (!existing) {
    const territories = (await api('GET', '/v1/territories?limit=200')).data.map((t) => t.id);
    const start = new Date(Date.now() + 2 * 3600e3); start.setUTCMinutes(0, 0, 0);
    const made = await write(`create event for ${territories.length} territories, ${start.toISOString()} → ${EVENT.end}`, 'POST', '/v1/appEvents', {
      type: 'appEvents',
      attributes: {
        referenceName: EVENT.referenceName, deepLink: EVENT.deepLink, badge: 'SPECIAL_EVENT', primaryLocale: 'en-US', priority: 'HIGH',
        purpose: 'APPROPRIATE_FOR_ALL_USERS', purchaseRequirement: 'NO_COST_ASSOCIATED',
        territorySchedules: [{ territories, publishStart: start.toISOString(), eventStart: start.toISOString(), eventEnd: EVENT.end }],
      },
      relationships: { app: { data: { type: 'apps', id: app.id } } },
    });
    id = made?.data.id;
  }
  if (!id) return console.log('  would add the localized names, descriptions and images');
  const all = { 'en-US': ENEVENT, ...Object.fromEntries(Object.entries(LOCALES).map(([l, t]) => [l, t.event])) };
  for (const [locale, ev] of Object.entries(all)) {
    const loc = await upsertLoc(`/v1/appEvents/${id}/localizations`, 'appEventLocalizations', 'appEvent', 'appEvents', id, locale, ev);
    const locId = loc?.data?.id ?? (await api('GET', `/v1/appEvents/${id}/localizations`)).data.find((l) => l.attributes.locale === locale)?.id;
    if (!locId) { console.log(`  would upload ${locale} images`); continue; }
    const shots = [];
    for (const s of (await api('GET', `/v1/appEventLocalizations/${locId}/appEventScreenshots`)).data) {
      const state = s.attributes.assetDeliveryState?.state;
      if (state === 'COMPLETE' || state === 'UPLOAD_COMPLETE') shots.push(s.attributes.appEventAssetType);
      else await write(`remove unfinished ${locale} ${s.attributes.appEventAssetType} upload (${state})`, 'DELETE', `/v1/appEventScreenshots/${s.id}`);
    }
    if (!shots.includes('EVENT_CARD')) await upload(locId, 'EVENT_CARD', EVENT.card);
    if (!shots.includes('EVENT_DETAILS_PAGE')) await upload(locId, 'EVENT_DETAILS_PAGE', EVENT.details);
  }
});

if (SUBMIT_BUILD && editable && !failures) {
  await step(`Submit ${editable.attributes.versionString} (${SUBMIT_BUILD}) and the event for review`, async () => {
    const v = editable.attributes.versionString;
    let build;
    for (let i = 0; i < 40 && !build; i++) { // a fresh upload can take a while to process
      const b = (await api('GET', `/v1/builds?filter[app]=${app.id}&filter[version]=${SUBMIT_BUILD}&filter[preReleaseVersion.version]=${v}&limit=1`)).data[0];
      if (b?.attributes.processingState === 'VALID') build = b;
      else { console.log(`  build ${SUBMIT_BUILD}: ${b?.attributes.processingState ?? 'not uploaded yet'}, waiting`); await new Promise((r) => setTimeout(r, 30000)); }
    }
    if (!build) throw new Error(`build ${SUBMIT_BUILD} never became ready`);
    if (build.attributes.usesNonExemptEncryption == null)
      await write('answer export compliance: no non-exempt encryption', 'PATCH', `/v1/builds/${build.id}`, { type: 'builds', id: build.id, attributes: { usesNonExemptEncryption: false } });
    if (APPLY) await api('PATCH', `/v1/appStoreVersions/${editable.id}/relationships/build`, { type: 'builds', id: build.id });
    console.log(`  ${APPLY ? 'done' : 'would'}: attach build ${SUBMIT_BUILD}`);
    const open = (await api('GET', `/v1/reviewSubmissions?filter[app]=${app.id}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW`)).data[0];
    const sub = open ?? (await write('open a review submission', 'POST', '/v1/reviewSubmissions', {
      type: 'reviewSubmissions', attributes: { platform: 'IOS' }, relationships: { app: { data: { type: 'apps', id: app.id } } },
    }))?.data;
    if (!sub) return console.log('  would add the version and the event, then submit');
    const items = (await api('GET', `/v1/reviewSubmissions/${sub.id}/items`)).data;
    const rel = { reviewSubmission: { data: { type: 'reviewSubmissions', id: sub.id } } };
    if (!items.some((i) => i.relationships?.appStoreVersion?.data))
      await write(`add version ${v}`, 'POST', '/v1/reviewSubmissionItems', { type: 'reviewSubmissionItems', relationships: { ...rel, appStoreVersion: { data: { type: 'appStoreVersions', id: editable.id } } } });
    const ev = (await api('GET', `/v1/apps/${app.id}/appEvents?limit=50`)).data.find((e) => e.attributes.referenceName === EVENT.referenceName);
    if (ev && ev.attributes.eventState === 'DRAFT') {
      try {
        await write('add the Snow Day event', 'POST', '/v1/reviewSubmissionItems', { type: 'reviewSubmissionItems', relationships: { ...rel, appEvent: { data: { type: 'appEvents', id: ev.id } } } });
      } catch (e) { console.log(`  event not added; run again with submit_event. ${e.message}`); }
    }
    await write('SUBMIT for review', 'PATCH', `/v1/reviewSubmissions/${sub.id}`, { type: 'reviewSubmissions', id: sub.id, attributes: { submitted: true } });
  });
}

if (SUBMIT_EVENT) {
  await step('Submit the Snow Day event on its own', async () => {
    const ev = (await api('GET', `/v1/apps/${app.id}/appEvents?limit=50`)).data.find((e) => e.attributes.referenceName === EVENT.referenceName);
    const settled = ['WAITING_FOR_REVIEW', 'IN_REVIEW', 'ACCEPTED', 'APPROVED', 'PUBLISHED', 'PAST', 'ARCHIVED'];
    if (!ev || settled.includes(ev.attributes.eventState)) return console.log(`  event state: ${ev?.attributes.eventState}, nothing to submit`);
    const sub = (await api('GET', `/v1/reviewSubmissions?filter[app]=${app.id}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW`)).data[0]
      ?? (await write('open a review submission', 'POST', '/v1/reviewSubmissions', {
        type: 'reviewSubmissions', attributes: { platform: 'IOS' }, relationships: { app: { data: { type: 'apps', id: app.id } } },
      }))?.data;
    if (!sub) return;
    await write('add the Snow Day event', 'POST', '/v1/reviewSubmissionItems', { type: 'reviewSubmissionItems', relationships: {
      reviewSubmission: { data: { type: 'reviewSubmissions', id: sub.id } }, appEvent: { data: { type: 'appEvents', id: ev.id } } } });
    await write('SUBMIT the event for review', 'PATCH', `/v1/reviewSubmissions/${sub.id}`, { type: 'reviewSubmissions', id: sub.id, attributes: { submitted: true } });
  });
}

console.log(failures ? `\n${failures} step(s) failed.` : `\nAll steps finished.${(SUBMIT_BUILD || SUBMIT_EVENT) && APPLY ? '' : ' Nothing was submitted for review.'}`);
process.exit(failures ? 1 : 0);
