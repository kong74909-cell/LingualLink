export class ApiError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

/**
 * The calls below that change something. `true`: the lists on screen load
 * again. Checking a text is `false`: the page keeps those itself, and reading
 * a language takes hundreds of them.
 */
export const CHANGES = {
  suspend: true,
  warn: true,
  lift: true,
  setReportStatus: true,
  decideAppeal: true,
  sendAnnouncement: true,
  withdrawAnnouncement: true,
  setMatching: true,
  reviewContent: false,
  saveContent: true,
  createMission: true,
  saveMission: true,
  setMissionStatus: true,
  deleteMission: true,
};

/** "?page=1&q=aina", without what is empty. */
export function query(params = {}) {
  const pairs = Object.entries(params).filter(([, v]) => v !== undefined && v !== null && v !== '');
  return pairs.length ? `?${new URLSearchParams(pairs)}` : '';
}

/** The admin endpoints of the LinguaLink API (backend/src/routes/admin.js). */
export function createApi({ baseUrl, token, fetchImpl = (...args) => fetch(...args) }) {
  async function call(method, path, body) {
    const access = await token();
    if (!access) throw new ApiError(401, 'unauthenticated', 'Sign in to continue.');
    let res;
    try {
      res = await fetchImpl(`${baseUrl}/admin${path}`, {
        method,
        headers: {
          Authorization: `Bearer ${access}`,
          ...(body === undefined ? {} : { 'Content-Type': 'application/json' }),
        },
        body: body === undefined ? undefined : JSON.stringify(body),
      });
    } catch {
      throw new ApiError(0, 'offline', "Can't reach the LinguaLink API. Check that it is running.");
    }
    if (res.status === 204) return null;
    const data = await res.json().catch(() => null);
    if (!res.ok) {
      throw new ApiError(
        res.status,
        data?.error?.code ?? 'error',
        data?.error?.message ?? `The request failed (${res.status}).`,
      );
    }
    return data;
  }

  return {
    me: () => call('GET', '/me'),
    overview: () => call('GET', '/overview'),
    statistics: (params) => call('GET', `/statistics${query(params)}`),
    users: (params) => call('GET', `/users${query(params)}`),
    user: (id) => call('GET', `/users/${encodeURIComponent(id)}`),
    suspend: (id, body) => call('POST', `/users/${encodeURIComponent(id)}/suspension`, body),
    warn: (id, body) => call('POST', `/users/${encodeURIComponent(id)}/warnings`, body),
    lift: (id, note) => call('DELETE', `/users/${encodeURIComponent(id)}/suspension`, note ? { note } : {}),
    reports: (params) => call('GET', `/reports${query(params)}`),
    report: (id) => call('GET', `/reports/${encodeURIComponent(id)}`),
    setReportStatus: (id, status, note) =>
      call('PATCH', `/reports/${encodeURIComponent(id)}`, note ? { status, note } : { status }),
    suspensions: (params) => call('GET', `/suspensions${query(params)}`),
    appeals: (params) => call('GET', `/appeals${query(params)}`),
    appeal: (id) => call('GET', `/appeals/${encodeURIComponent(id)}`),
    decideAppeal: (id, decision, reply) =>
      call('PATCH', `/appeals/${encodeURIComponent(id)}`, reply ? { decision, reply } : { decision }),
    announcements: (params) => call('GET', `/announcements${query(params)}`),
    sendAnnouncement: (body) => call('POST', '/announcements', body),
    withdrawAnnouncement: (id) => call('POST', `/announcements/${encodeURIComponent(id)}/withdrawal`),
    matching: () => call('GET', '/settings/matching'),
    setMatching: (body) => call('PUT', '/settings/matching', body),
    content: () => call('GET', '/content'),
    reviewContent: (body) => call('PUT', '/content/reviews', body),
    contentHistory: (kind, id) => call('GET', `/content/${kind}/${encodeURIComponent(id)}/history`),
    saveContent: (kind, id, body) => call('PUT', `/content/${kind}/${encodeURIComponent(id)}`, body),
    missions: () => call('GET', '/missions'),
    mission: (id) => call('GET', `/missions/${encodeURIComponent(id)}`),
    createMission: (body) => call('POST', '/missions', body),
    saveMission: (id, body) => call('PUT', `/missions/${encodeURIComponent(id)}`, body),
    setMissionStatus: (id, status) => call('PATCH', `/missions/${encodeURIComponent(id)}`, { status }),
    deleteMission: (id) => call('DELETE', `/missions/${encodeURIComponent(id)}`),
  };
}
