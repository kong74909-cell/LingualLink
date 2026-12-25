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

/**
 * The kinds of OpenStreetMap are wide: a calligraphy class counts as a language
 * school, and a tea counter as a café. Only the name can tell them apart.
 * These names say that a place is not one to sit down and practise at.
 */
const UNSUITABLE = {
  // For the pupils, patients or staff only.
  library: /sekolah|\bschool|\bsmk\b|matrikulasi|中学|hospital|medical/i,
  // Ordinary schools, and classes that teach something else.
  school: /sekolah|\b(smk|sk|sjkc?|sjkt)\b|calligraphy|书法|書法|书画/i,
  // Halls that open for events, offices, places to worship or to stay.
  community:
    /dewan|\bhall\b|balai|auditorium|pejabat|khidmat|\boffice\b|\bk?adun\b|\bdun\b|kospen|rukun tetangga|\bkrt\b|persatuan|masjid|surau|gereja|church|islam|homestay|club ?house|sukan|sports|jawatankuasa|majlis|parlimen/i,
  cafe: new RegExp(
    [
      // Counters for tea, juice and ice cream to take away.
      /tealive|mixue|蜜雪|bingxue|bing ?chun|\bai[ -]?cha\b|we ?drink|share ?tea|gong ?cha|貢茶|chatime|daboba|cool ?blog|xing ?fu ?tang|tiger sugar|each ?a ?cup|momoyo|auntea|lucky ?cup|ding ?tea|chun ?yang|\bkoi\b|coco fresh|\bt4\b|(^|\/ )tea co\b|liho|shuyi|\bu-?tea\b|嘉壹|black whale|琉璃鲸|yomie|yi ?he ?tang|happy lemon|chat time|pann tea|hi ?caa|beutea|chatramue|meaotea|\botea\b|panntea|instea|royaltea|\bh!?caa|\bboost\b|boba|bubble|coconut (shake|stand)|奶茶|\bjuice/,
      // Stalls, food courts and canteens.
      /war[uo]ng|gerai|\bstall|hawker|food ?(court|cent|street|corner|junction|republic)|selera|kantin|canteen|[ck]afeteria|dewan makan/,
      // Not open, or something else.
      /opening soon|\bclosed\b|\btutup\b|\bbeer\b|\bpub\b|shisha|karaoke|\bdarts\b|\bgym\b|fitness|barber|poliklinik|\blego\b|lotus cars|family ?mart|express mart|grocery shop|fruit farm/,
    ]
      .map((r) => r.source)
      .join('|'),
    'i',
  ),
};

/** A place that is named after a dish, unless it calls itself a café too. */
const DISH =
  /satay|\bsate\b|kuay|\bk[wu]ay\b|kueh|nasi\b|\bmee\b|laksa|burger|restoran|restaurant|rojak|cendol|\broti\b|pizza|bak ?kut|chicken|ayam|\btom ?yam|bakso|\bikan\b|seafood|steamboat|sushi|ramen|noodle|dim ?s[ua]m|curry|briyani|porridge|goreng|grill|\bbbq\b|steak ?house|shaw?arma|sharwarma|lemang|yong ?tau ?fu|tong sui|糖水|kacang|durian|榴莲|yogh?urt|酸奶|kedai makan\b|ice ?cream|ais ?krim|gelato|美食|海鲜|炒|粿|面|粥/i;
const CAFE = /caf[eé]|kafe|coffee|kopi|bistro|咖啡|茶餐?室/i;

/** These two kinds hold so much else that the name has to say what they are. */
const SUITABLE = {
  school:
    /language|bahasa|english|inggeris|\barab|chinese|mandarin|中文|华文|korean|japanese|日语|goethe|alliance fran|\blingu/i,
  community:
    /(pusat|kompleks) .*(kom+uni?ti|belia|perpaduan)|com+unity (cent|hub|library|complex)|cultural cent|kebudayaan|文化中心|internet|\bnadi\b|\bpedi\b|sebaran maklumat|pembelajaran|youth cent|rakan muda|innovation|\bruang\b|\by[mw]ca\b|christian association/i,
};

/** Whether the names of [place] fit a place to practise a language at. */
export function suits({ kind, name, name_en, name_zh, name_ms }) {
  const names = [name, name_en, name_zh, name_ms].filter(Boolean).join(' / ');
  if (UNSUITABLE[kind].test(names)) return false;
  if (kind === 'cafe') return !DISH.test(names) || CAFE.test(names);
  return SUITABLE[kind]?.test(names) ?? true;
}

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

/** All suitable places in a fixed order. One that is on the map twice is kept once. */
export function toPlaces(elements) {
  const kept = new Map();
  const near = (a, b) => Math.abs(a.lat - b.lat) < 0.0005 && Math.abs(a.lon - b.lon) < 0.0005;
  for (const place of elements.map(toPlace).filter((place) => place && suits(place))) {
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
