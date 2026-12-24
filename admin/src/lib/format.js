/** Report and suspension reasons, worded as in the app's report sheet. */
export const REASONS = {
  harassment: { label: 'Harassment or bullying', short: 'Harassment' },
  unwanted_messages: { label: 'Unwanted messages', short: 'Unwanted messages' },
  inappropriate: { label: 'Sexual or inappropriate content', short: 'Inappropriate content' },
  spam: { label: 'Spam or scam', short: 'Spam / Scam' },
  promotion: { label: 'Advertising or off-topic promotion', short: 'Off-topic promotion' },
  underage: { label: 'Seems to be under 18', short: 'Under 18' },
  other: { label: 'Something else', short: 'Other' },
};

/** Someone who seems under 18 is suspended, not warned. */
export const WARNING_REASONS = Object.keys(REASONS).filter((code) => code !== 'underage');

export const reasonLabel = (code, short = true) => REASONS[code]?.[short ? 'short' : 'label'] ?? code;

export const DURATIONS = [
  { code: '24h', label: '24 Hours' },
  { code: '7d', label: '7 Days' },
  { code: '30d', label: '30 Days' },
  { code: 'permanent', label: 'Permanent' },
];

export const durationLabel = (code) => DURATIONS.find((d) => d.code === code)?.label ?? code;

export const EXCHANGES = {
  mutual: 'Mutual exchange',
  one_way: 'One-way practice',
  fellow: 'Fellow learner',
};

/** How each audit-log action reads, and the pill shown next to it. */
export const ACTIONS = {
  suspend: { label: 'Account suspended', pill: ['Suspended', 'danger'] },
  lift_suspension: { label: 'Suspension lifted', pill: ['Restored', 'lime'] },
  warn: { label: 'Member warned', pill: ['Warned', 'purple'] },
  report_reviewing: { label: 'Report marked in review', pill: ['In review', 'purple'] },
  report_resolved: { label: 'Report resolved', pill: ['Resolved', 'lime'] },
  report_dismissed: { label: 'Report dismissed', pill: ['Dismissed', 'grey'] },
  report_reopened: { label: 'Report reopened', pill: ['Open', 'purple'] },
  appeal_approved: { label: 'Appeal approved', pill: ['Approved', 'lime'] },
  appeal_rejected: { label: 'Appeal rejected', pill: ['Rejected', 'grey'] },
  mission_created: { label: 'Mission created', pill: ['Draft', 'grey'] },
  mission_updated: { label: 'Mission edited', pill: ['Edited', 'purple'] },
  mission_published: { label: 'Mission published', pill: ['Published', 'lime'] },
  mission_unpublished: { label: 'Mission unpublished', pill: ['Draft', 'grey'] },
  mission_deleted: { label: 'Mission deleted', pill: ['Deleted', 'danger'] },
  announcement_sent: { label: 'Announcement sent', pill: ['Sent', 'lime'] },
  announcement_withdrawn: { label: 'Announcement withdrawn', pill: ['Withdrawn', 'grey'] },
  matching_paused: { label: 'Matching paused', pill: ['Paused', 'danger'] },
  matching_message_changed: { label: 'Pause message changed', pill: ['Edited', 'purple'] },
  matching_resumed: { label: 'Matching resumed', pill: ['On', 'lime'] },
  content_updated: { label: 'Course text changed', pill: ['Edited', 'purple'] },
};

/** An audit entry's label; deck entries say "Deck" instead of "Mission". */
export function actionLabel(entry) {
  const label = ACTIONS[entry.action]?.label ?? entry.action;
  return entry.details?.kind === 'deck' ? label.replace('Mission', 'Deck') : label;
}

export const KINDS = { mission: 'Guided missions', deck: 'Vocabulary decks' };

export const LEVELS = { beginner: 'Beginner', intermediate: 'Intermediate', advanced: 'Advanced' };

export const MISSION_STATUS = { published: ['Published', 'lime'], draft: ['Draft', 'grey'] };

export const ANNOUNCEMENT_STATE = { sent: ['Sent', 'lime'], withdrawn: ['Withdrawn', 'grey'] };

export const REPORT_STATUS = {
  open: ['Open', 'purple'],
  reviewing: ['In review', 'purple'],
  resolved: ['Resolved', 'lime'],
  dismissed: ['Dismissed', 'grey'],
};

export const SANCTION_STATE = {
  active: ['Suspended', 'danger'],
  expired: ['Expired', 'grey'],
  lifted: ['Lifted', 'lime'],
};

/** "Closed": the suspension was over before anyone decided. */
export const APPEAL_STATE = {
  pending: ['Pending', 'purple'],
  approved: ['Approved', 'lime'],
  rejected: ['Rejected', 'grey'],
  closed: ['Closed', 'grey'],
};

export const PRIORITY = {
  high: ['High', 'danger'],
  medium: ['Medium', 'purple'],
  low: ['Low', 'grey'],
};

const time = new Intl.DateTimeFormat('en-GB', { hour: '2-digit', minute: '2-digit' });
const day = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric' });

function sameDay(a, b) {
  return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
}

/** "Today, 10:42", "Yesterday, 09:54" or "15 Dec 2026, 10:42". */
export function when(iso, now = new Date()) {
  if (!iso) return '—';
  const d = new Date(iso);
  const yesterday = new Date(now);
  yesterday.setDate(now.getDate() - 1);
  if (sameDay(d, now)) return `Today, ${time.format(d)}`;
  if (sameDay(d, yesterday)) return `Yesterday, ${time.format(d)}`;
  return `${day.format(d)}, ${time.format(d)}`;
}

/** "15 Dec 2026". */
export const date = (iso) => (iso ? day.format(new Date(iso)) : '—');

// The API's calendar days ("2026-12-23") are the same day in every time zone.
const utc = (options) => {
  const format = new Intl.DateTimeFormat('en-GB', { ...options, timeZone: 'UTC' });
  return (isoDay) => format.format(new Date(`${isoDay}T00:00:00Z`));
};

/** "23 Dec". */
export const dayMonth = utc({ day: 'numeric', month: 'short' });
const fullDay = utc({ weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' });
const plainDay = utc({ day: 'numeric', month: 'short', year: 'numeric' });

/** "Wed, 23 Dec 2026", or "17 Dec – 23 Dec 2026" for more than one day. */
export const dayRange = (from, to) => (from === to ? fullDay(from) : `${dayMonth(from)} – ${plainDay(to)}`);

/** "12 min" or "1 h 5 min" between two times. */
export function duration(start, end) {
  if (!start || !end) return null;
  const minutes = Math.max(0, Math.round((new Date(end) - new Date(start)) / 60000));
  if (minutes < 60) return `${minutes} min`;
  return `${Math.floor(minutes / 60)} h ${minutes % 60} min`;
}

/** "↑ 3 vs last week" style change between two counts. */
export function change(now, before, than = 'last week') {
  const diff = (now ?? 0) - (before ?? 0);
  if (diff === 0) return { text: `Same as ${than}`, tone: 'muted' };
  return { text: `${diff > 0 ? '↑' : '↓'} ${number(Math.abs(diff))} vs ${than}`, tone: diff > 0 ? 'up' : 'down' };
}

export const number = (n) => new Intl.NumberFormat('en-GB').format(n ?? 0);

export const initial = (name) => (name?.trim()?.[0] ?? '?').toUpperCase();
