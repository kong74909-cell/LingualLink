import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';

import { App } from './App.jsx';
import { framed } from './lib/framed.js';
import { supabaseAuth } from './lib/supabase.js';
import './styles.css';

const root = createRoot(document.getElementById('root'));

try {
  if (framed()) throw new Error('Open the admin panel in a tab of its own.');
  const auth = supabaseAuth();
  root.render(
    <StrictMode>
      <App auth={auth} apiUrl={import.meta.env.VITE_API_URL || '/api/v1'} />
    </StrictMode>,
  );
} catch (error) {
  root.render(
    <main className="signin">
      <div className="notice error" role="alert">
        {error.message}
      </div>
    </main>,
  );
}
