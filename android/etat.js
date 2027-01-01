// Dit dans le journal ce que la page montre vraiment. node android/etat.js <étape>
// Avec `signal` en plus : envoie à l'appli le signal du glissement vers le bas, car YouTube refuse
// de lire les vidéos sur les serveurs de GitHub (« confirmer que vous n'êtes pas un robot »).
// Demande `adb forward tcp:9222 localabstract:webview_devtools_remote_<pid>`.
const signal = process.argv[3] === 'signal' ? `doseAndroid.postMessage('{"type":"mini"}');`
  : (process.argv[3] || '').startsWith('code:') ? process.argv[3].slice(5) + ';' : '';
const code = signal + `JSON.stringify((() => {
  const p = document.querySelector('#player-container-id'), v = document.querySelector('#movie_player video');
  const r = p && p.getBoundingClientRect();
  return { adresse: location.pathname + location.search, dose: !!window.__dose, pont: !!window.doseAndroid,
    config: window.__doseConfig && { last: __doseConfig.last, paused: __doseConfig.paused },
    lecteur: r && [r.left, r.top, r.width, r.height].map(Math.round), fenetre: [innerWidth, innerHeight, devicePixelRatio],
    video: v && { temps: Math.round(v.currentTime), arret: v.paused, pret: v.readyState },
    petit: document.documentElement.hasAttribute('data-dose-mini'),
    texte: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 300) };
})())`;
(async () => {
  const pages = (await (await fetch('http://127.0.0.1:9222/json')).json()).filter(p => p.type === 'page');
  console.log(process.argv[2], ':', pages.length, 'page(s)');
  for (const page of pages) await new Promise(done => {
    const ws = new WebSocket(page.webSocketDebuggerUrl);
    setTimeout(done, 8000).unref();
    ws.onopen = () => ws.send(JSON.stringify({ id: 1, method: 'Runtime.evaluate', params: { expression: code } }));
    ws.onmessage = m => { const d = JSON.parse(m.data); if (d.id === 1) { console.log(' ', d.result.result.value || JSON.stringify(d.result)); ws.close(); done(); } };
    ws.onerror = () => { console.log('  page muette'); done(); };
  });
  process.exit(0);
})().catch(e => { console.log(process.argv[2], ': pas de réponse,', e.message); });
