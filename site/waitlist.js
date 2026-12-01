// The Android waitlist form: sends without leaving the page; works as a plain form without JavaScript.
(() => {
  const form = document.querySelector('.waitlist-form');
  if (!form) return;
  const note = form.querySelector('.waitlist-note');
  const show = (text, ok) => { note.textContent = text; note.dataset.state = ok ? 'ok' : 'error'; };
  const q = new URLSearchParams(location.search).get('waitlist');
  if (q === 'ok') show('You’re on the list. It will wait for you.', true);
  if (q === 'error') show('Couldn’t save that. Try again in a minute.', false);
  form.addEventListener('submit', async e => {
    e.preventDefault();
    const button = form.querySelector('button');
    button.disabled = true;
    try {
      const r = await fetch(form.action, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify(Object.fromEntries(new FormData(form))),
      });
      const data = await r.json().catch(() => ({}));
      if (data.ok) { show('You’re on the list. It will wait for you.', true); form.reset(); }
      else show(data.error || 'Couldn’t save that. Try again in a minute.', false);
    } catch {
      show('Couldn’t save that. Try again in a minute.', false);
    } finally {
      button.disabled = false;
    }
  });
})();
