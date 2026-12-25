import { cleanup } from '@testing-library/react';
import { afterEach } from 'vitest';

// jsdom has no scrolling.
window.scrollTo = () => {};

afterEach(() => {
  cleanup();
  window.location.hash = '';
});
