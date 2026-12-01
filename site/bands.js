// The phones down the page are playable too, one action each: feed it, poke it, toss snacks,
// catch it up to something, dress it. Nothing is saved.
(() => {
  if (!window.LMGremlin) return;
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  document.querySelectorAll('.mini-phone').forEach(phone => {
    const $ = s => phone.querySelector(s);
    const screen = $('.screen'), g = $('[data-gremlin="full"]'), bubble = $('.bubble'), zone = $('.pet-zone'), hat = $('.hat');
    const st = { score: 1248, fed: 0, pokes: [], furious: false, calm: 0, busy: false };
    const mood = m => window.LMGremlin.mood(g, m);
    let restT, sayT;
    const rest = ms => { clearTimeout(restT); restT = setTimeout(() => mood(st.furious ? 'furious' : 'calm'), ms); };
    const say = (text, ms = 1900) => {
      bubble.textContent = text; bubble.classList.add('on');
      clearTimeout(sayT); sayT = setTimeout(() => bubble.classList.remove('on'), ms);
    };
    const points = n => {
      st.score += n;
      $('.score-n').textContent = st.score.toLocaleString('en-US');
      const f = document.createElement('span');
      f.className = 'float ' + (n > 0 ? 'gain' : 'loss');
      f.textContent = (n > 0 ? '+' : '−') + Math.abs(n);
      $('.score').append(f);
      setTimeout(() => f.remove(), 1000);
    };
    const hop = () => { g.classList.remove('hopping'); void g.offsetWidth; g.classList.add('hopping'); };
    // A cookie from the bottom of the screen to its mouth; caught or not.
    const cookie = (caught, done) => {
      if (reduced.matches) return done();
      const s = screen.getBoundingClientRect(), z = zone.getBoundingClientRect();
      const c = document.createElement('span');
      c.className = 'cookie-fly';
      screen.append(c);
      const x0 = s.width / 2, y0 = s.height * 0.86;
      const x1 = z.left - s.left + z.width * (caught ? 0.5 : 0.95), y1 = z.top - s.top + z.height * (caught ? 0.55 : 0.1);
      c.animate([
        { transform: `translate(${x0}px, ${y0}px) translate(-50%, -50%) scale(1)` },
        { transform: `translate(${(x0 + x1) / 2}px, ${Math.min(y0, y1) - 50}px) translate(-50%, -50%) scale(1.15)`, offset: 0.5 },
        { transform: `translate(${x1}px, ${y1}px) translate(-50%, -50%) scale(${caught ? 0.4 : 1})`, opacity: caught ? 1 : 0 },
      ], { duration: 560, easing: 'ease-in' }).onfinish = () => { c.remove(); done(); };
    };
    const pet = () => {
      if (st.furious) {
        if (++st.calm < 3) return say('…keep going.');
        st.furious = false; st.pokes = []; screen.classList.remove('is-furious');
        mood('happy'); say('fine. hehehe.'); return rest(1300);
      }
      mood('happy'); say(['hehehe', 'more.', 'that’s the spot.'][Math.floor(Math.random() * 3)]); points(1); rest(1100);
    };
    const poke = () => {
      if (st.furious) { points(-1); mood('furious'); return say('NOT. NOW.'); }
      const now = Date.now();
      st.pokes = st.pokes.filter(t => now - t < 6000); st.pokes.push(now);
      if (st.pokes.length >= 5) {
        st.furious = true; st.calm = 0; screen.classList.add('is-furious');
        mood('furious'); points(-3); return say('too many pokes. pet me.', 2600);
      }
      mood('cross'); points(-1); say(['hey.', 'rude.', 'stop that.', 'one more. I dare you.'][st.pokes.length - 1]); rest(900);
    };
    const acts = {
      feed() {
        if (st.busy) return;
        if (st.fed >= 3) { mood('cross'); say('I’m full. later.'); setTimeout(() => { st.fed = 0; }, 8000); return rest(1200); }
        st.busy = true;
        cookie(true, () => { st.busy = false; st.fed++; mood('chew'); say(st.fed === 3 ? 'gone. mysterious.' : 'nom.'); points(2); rest(1500); });
      },
      poke,
      toss() {
        if (st.busy) return;
        st.busy = true;
        const caught = Math.random() < 0.7;
        cookie(caught, () => {
          st.busy = false;
          if (caught) { mood('chew'); hop(); say('caught it!'); points(5); } else { mood('cross'); say('miss! again.'); }
          rest(1300);
        });
      },
      let() { mood('happy'); hop(); say('it’s mine now.'); points(2); $('.prop').classList.add('gone'); rest(1400); again(); },
      stop() { mood('cross'); say('fine. FINE.'); points(2); $('.prop').classList.add('gone'); rest(1400); again(); },
      crown: () => dress('crown', 'royal menace.'),
      party: () => dress('party', 'it’s my birthday now.'),
      leaf: () => dress('leaf', 'a leaf. classy.'),
      none: () => dress('', 'naked. how dare you.'),
    };
    const again = () => setTimeout(() => $('.prop')?.classList.remove('gone'), 6000);
    const HATS = {
      crown: '<svg viewBox="0 0 40 40"><path d="M4 30 7 12l8 9 5-13 5 13 8-9 3 18Z" fill="#FFD46B" stroke="#B8860B" stroke-width="2" stroke-linejoin="round"/><circle cx="20" cy="24" r="3" fill="#E5484D"/></svg>',
      party: '<svg viewBox="0 0 40 40"><path d="M20 3 31 34H9Z" fill="#7C5CFF" stroke="#241F33" stroke-width="2" stroke-linejoin="round"/><path d="M14 20h12M11 28h18" stroke="#FFD46B" stroke-width="3"/><circle cx="20" cy="4" r="3.5" fill="#FF7A2F"/></svg>',
      leaf: '<svg viewBox="0 0 40 40"><path d="M20 34V22" stroke="#3D8B3D" stroke-width="3" stroke-linecap="round"/><path d="M20 22C8 22 6 10 8 6c10 0 14 8 12 16Zm0 0c10-1 13-10 12-15-9 1-13 8-12 15Z" fill="#59B35A"/></svg>',
    };
    const dress = (h, line) => { hat.innerHTML = HATS[h] || ''; mood('happy'); hop(); say(line); rest(1200); };
    zone.addEventListener('click', phone.dataset.mini === 'poke' ? poke : pet);
    $('.prop')?.addEventListener('click', () => { mood('alert'); say('I found a sock.', 2400); });
    phone.querySelectorAll('[data-act]').forEach(b => b.addEventListener('click', () => acts[b.dataset.act]()));
  });
})();
