// Gets a newer list of the places in "Nearby facilities" from OpenStreetMap:
//
//   node tool/places.mjs
//
// The app searches assets/places-my.json on the phone, so a new list reaches
// members with the next version of the app.
import { writeFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';

/** OpenStreetMap's name for each kind of place in the app. */
const KINDS = {
  library: 'library',
  language_school: 'school',
  cafe: 'cafe',
  community_centre: 'community',
};

/** The Overpass question for every named place of these kinds in Malaysia. */
export const PLACES_QUERY = `[out:json][timeout:55];
area["ISO3166-1"="MY"][admin_level=2]->.country;
nwr(area.country)["amenity"~"^(${Object.keys(KINDS).join('|')})$"]["name"];
out center tags;`;

const clean = (text, max) => {
  const value = text?.replace(/\s+/g, ' ').trim();
  return value && value.length <= max ? value : undefined;
};

/** Not for everyone, or closed for good. */
const closedToVisitors = (tags) =>
  ['private', 'no'].includes(tags.access) || /kakitangan sahaja|staff only/i.test(tags.name);

/** One OpenStreetMap object as an entry of the list, or null if it is no use. */
export function toPlace({ type, id, lat, lon, center, tags = {} }) {
  const kind = KINDS[tags.amenity];
  const name = clean(tags.name, 120);
  const at = center ?? { lat, lon };
  if (!kind || !name || at.lat === undefined || closedToVisitors(tags)) return null;
  const other = (code) => {
    const value = clean(tags[`name:${code}`], 120);
    return value === name ? undefined : value;
  };
  // A house number alone says nothing.
  const street = tags['addr:street'] && [tags['addr:housenumber'], tags['addr:street']].filter(Boolean).join(' ');
  return {
    id: type[0] + id,
    kind,
    name,
    name_en: other('en'),
    name_zh: other('zh'),
    name_ms: other('ms'),
    // About a metre.
    lat: Number(at.lat.toFixed(5)),
    lon: Number(at.lon.toFixed(5)),
    address: clean(tags['addr:full'] ?? [street, tags['addr:city']].filter(Boolean).join(', '), 200),
    hours: clean(tags.opening_hours, 200),
    wifi: { wlan: true, yes: true, no: false }[tags.internet_access],
  };
}

/** All places in a fixed order. One that is on the map twice is kept once. */
export function toPlaces(elements) {
  const kept = new Map();
  const near = (a, b) => Math.abs(a.lat - b.lat) < 0.0005 && Math.abs(a.lon - b.lon) < 0.0005;
  for (const place of elements.map(toPlace).filter(Boolean)) {
    const key = `${place.kind} ${place.name.toLowerCase()}`;
    const same = kept.get(key) ?? [];
    if (!same.some((p) => near(p, place))) kept.set(key, [...same, place]);
  }
  return [...kept.values()].flat().sort((a, b) => a.kind.localeCompare(b.kind) || a.id.localeCompare(b.id));
}

/** The text of assets/places-my.json: one place on each line, so changes are easy to see. */
export function placesFile(places, date) {
  const about = {
    source: 'OpenStreetMap',
    license: '© OpenStreetMap contributors, Open Database License (ODbL) 1.0: https://www.openstreetmap.org/copyright',
    date,
  };
  const head = JSON.stringify(about, null, 1).slice(0, -2);
  return `${head},\n "places": [\n${places.map((p) => JSON.stringify(p)).join(',\n')}\n]}\n`;
}

async function download() {
  const res = await fetch('https://overpass-api.de/api/interpreter', {
    method: 'POST',
    headers: { 'User-Agent': 'language-practice-places-import/1.0' },
    body: new URLSearchParams({ data: PLACES_QUERY }),
    signal: AbortSignal.timeout(90_000),
  });
  if (!res.ok) throw new Error(`OpenStreetMap is busy (${res.status}). Try again in a few minutes.`);
  const { elements, osm3s, remark } = await res.json();
  // A question that ran out of time still answers 200, with only some places.
  if (remark || !elements?.length) throw new Error('OpenStreetMap sent an incomplete list. Try again in a few minutes.');
  const places = toPlaces(elements);
  await writeFile(new URL('../assets/places-my.json', import.meta.url), placesFile(places, osm3s.timestamp_osm_base.slice(0, 10)));
  console.log(`Saved ${places.length} places in assets/places-my.json.`);
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  await download().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
