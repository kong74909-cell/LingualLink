import { useState } from 'react';

const defaults = { nickname: '', size: 'standard', font: 'inter', reports: true, appeals: true };

function read(key) {
  try {
    const saved = JSON.parse(localStorage.getItem(key));
    if (!saved) return defaults;
    return {
      nickname: typeof saved.nickname === 'string' ? saved.nickname.slice(0, 40) : '',
      size: ['small', 'large'].includes(saved.size) ? saved.size : defaults.size,
      font: saved.font === 'system' ? 'system' : defaults.font,
      reports: saved.reports !== false,
      appeals: saved.appeals !== false,
    };
  } catch {
    return defaults;
  }
}

// The shell remounts when the signed-in account changes.
export function usePreferences(adminId) {
  const key = `lingualink.admin.preferences.${adminId}`;
  const [values, setValues] = useState(() => read(key));
  const [temporary, setTemporary] = useState(false);

  function update(patch) {
    const next = { ...values, ...patch };
    setValues(next);
    try {
      localStorage.setItem(key, JSON.stringify(next));
      setTemporary(false);
    } catch {
      setTemporary(true);
    }
  }

  return { values, update, temporary, reset: () => update(defaults) };
}
