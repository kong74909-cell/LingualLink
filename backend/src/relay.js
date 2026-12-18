import { createHmac } from 'node:crypto';
import { z } from 'zod';

// Which servers a call may use to connect. Most calls connect phone to phone
// with the help of a STUN server; on networks that block that, a TURN relay
// passes the audio and video through instead. The relay's key stays on the
// API: each person gets their own password, which expires by itself and is
// cancelled when the call ends.

export const DEFAULT_STUN = 'stun:stun.l.google.com:19302';
const CLOUDFLARE = 'https://rtc.live.cloudflare.com/v1/turn/keys';

// Long enough for any practice call; passwords are cancelled at hang-up anyway.
const TTL_SECONDS = 4 * 60 * 60;

const generated = z.object({
  iceServers: z.array(z.object({
    urls: z.union([z.string(), z.array(z.string())]),
    username: z.string().max(512).optional(),
    credential: z.string().max(512).optional(),
  })).min(1).max(10),
});

// Browsers and phones refuse port 53, so it would only slow connecting down.
const usable = (url) => /^(stun|turns?):[^\s]+$/.test(url) && !/:53(\?|$)/.test(url);

/**
 * @param {object} options
 * @param {string} [options.stunUrl]
 * @param {{keyId: string, apiToken: string}} [options.cloudflare] Cloudflare Realtime TURN key
 * @param {{urls: string[], secret: string}} [options.coturn] a self-hosted coturn server
 */
export function createRelay({
  stunUrl = DEFAULT_STUN,
  cloudflare,
  coturn,
  fetch = globalThis.fetch,
  log = console,
  now = Date.now,
  timeoutMs = 4000,
} = {}) {
  const keyUrl = cloudflare && `${CLOUDFLARE}/${encodeURIComponent(cloudflare.keyId)}`;
  const headers = cloudflare && {
    authorization: `Bearer ${cloudflare.apiToken}`,
    'content-type': 'application/json',
  };

  function why(error) {
    if (error?.name === 'TimeoutError') return `no answer within ${timeoutMs / 1000} s`;
    return error?.status ? `Cloudflare answered ${error.status}` : error?.reason ?? 'network error';
  }

  // One person's password, or null when Cloudflare cannot give one right now.
  async function issue() {
    try {
      const res = await fetch(`${keyUrl}/credentials/generate-ice-servers`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ ttl: TTL_SECONDS }),
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (!res.ok) throw { status: res.status };
      const parsed = generated.safeParse(await res.json());
      if (!parsed.success) throw { reason: 'an unexpected reply' };
      const servers = parsed.data.iceServers
        .map((s) => ({ ...s, urls: [s.urls].flat().filter(usable) }))
        .filter((s) => s.urls.length);
      const username = servers.find((s) => s.username && s.credential)?.username;
      if (!username) throw { reason: 'a reply without a relay password' };
      return { servers, username };
    } catch (error) {
      log.error(`Relay password not issued (${why(error)}). The call will try to connect directly.`);
      return null;
    }
  }

  async function revoke(username) {
    try {
      const res = await fetch(`${keyUrl}/credentials/${encodeURIComponent(username)}/revoke`, {
        method: 'POST',
        headers: { authorization: headers.authorization },
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (!res.ok && res.status !== 404) throw { status: res.status };
      return true;
    } catch (error) {
      log.error(`Could not cancel a relay password (${why(error)}). It expires by itself within 4 hours.`);
      return false;
    }
  }

  // coturn's REST scheme: the password is an HMAC of "expiry:name".
  function coturnServer(sessionId) {
    const username = `${Math.floor(now() / 1000) + TTL_SECONDS}:${sessionId}`;
    const credential = createHmac('sha1', coturn.secret).update(username).digest('base64');
    return { urls: coturn.urls, username, credential };
  }

  return {
    kind: cloudflare ? 'cloudflare' : coturn ? 'coturn' : 'none',

    /**
     * Servers for each of the two people in a call. Never fails: without a
     * relay, people still get STUN and connect directly where they can.
     * Pass `passwords` to `release` when the call ends; another API server
     * may do that.
     */
    async forCall(sessionId) {
      const issued = cloudflare ? await Promise.all([issue(), issue()]) : [null, null];
      const own = coturn ? [coturnServer(sessionId)] : [];
      return {
        servers: issued.map((i) => [...(i?.servers ?? [{ urls: stunUrl }]), ...own]),
        // Named by their usernames: the secret part is not needed to cancel.
        passwords: issued.filter(Boolean).map((i) => i.username),
      };
    },

    /**
     * Cancels relay passwords. Resolves to one true/false per password once
     * Cloudflare has answered; never rejects. Cloudflare stops billing a
     * cancelled password at once, though it may accept it for a few more
     * minutes.
     */
    release: (passwords) => Promise.all(cloudflare ? passwords.map(revoke) : []),
  };
}
