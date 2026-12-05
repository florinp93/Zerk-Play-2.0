const _style = '''
:root{color-scheme:dark;--bg:#0B0B12;--surface:#16161F;--high:#24243A;--outline:#ffffff22;--text:#fff;--muted:#ffffffb3;--accent:#6C63FF;--bad:#FF5D6C}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{height:100%}
body{margin:0;background:radial-gradient(circle at 10% 0%,#221E4A,var(--bg) 60%) fixed;color:var(--text);font:16px/1.4 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;user-select:none;-webkit-user-select:none;touch-action:manipulation}
main{max-width:420px;margin:0 auto;padding:24px 20px 40px;display:flex;flex-direction:column;align-items:center;gap:28px;min-height:100%}
header{display:flex;align-items:center;gap:12px;align-self:stretch}
.logo{width:40px;height:40px;border-radius:12px;background:var(--accent);display:grid;place-items:center;font-weight:800;font-size:20px}
h1{font-size:20px;margin:0;flex:1}
#status{font-size:13px;color:var(--muted)}#status.bad{color:var(--bad)}
.pad{position:relative;width:300px;height:300px;border-radius:50%;background:var(--surface);border:1px solid var(--outline)}
.pad button{position:absolute;border:0;background:transparent;color:var(--text);font-size:34px;width:100px;height:100px;display:grid;place-items:center;border-radius:50%}
.pad .up{left:100px;top:0}.pad .down{left:100px;bottom:0}.pad .left{left:0;top:100px}.pad .right{right:0;top:100px}
.pad .ok{left:90px;top:90px;width:120px;height:120px;background:var(--high);font:700 22px system-ui,sans-serif;border:1px solid var(--outline)}
.row{display:flex;gap:16px;justify-content:center;align-self:stretch}
.row button{flex:1;max-width:120px;height:64px;border-radius:20px;border:1px solid var(--outline);background:var(--surface);color:var(--text);font-size:26px}
button:active,button.on{background:var(--accent)!important}
form{align-self:stretch}
input{width:100%;font:inherit;font-size:28px;letter-spacing:.3em;text-align:center;color:var(--text);background:var(--high);border:1.5px solid var(--outline);border-radius:12px;padding:12px 14px}
.go{width:100%;font:600 17px system-ui,sans-serif;color:#fff;background:var(--accent);border:0;border-radius:999px;padding:15px;margin-top:12px}
p.bad{color:var(--bad)}
''';

String _shell(String body, {String script = ''}) => '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<meta name="theme-color" content="#0B0B12"><title>Zerk Play remote</title><style>$_style</style></head>
<body><main>$body</main>$script</body></html>''';

String remoteCodePage({bool wrongCode = false}) => _shell('''
<header><div class="logo">Z</div><h1>Zerk Play remote</h1></header>
<form method="get" action="/">
<p>Enter the 6-digit code shown on the TV.</p>
<input name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" autofocus required>
${wrongCode ? '<p class="bad">That code doesn\'t match. Check the TV and try again.</p>' : ''}
<button class="go" type="submit">Connect</button>
</form>''');

String remotePage() => _shell('''
<header><div class="logo">Z</div><h1>Zerk Play</h1><span id="status">Connected</span></header>
<div class="pad">
<button class="up" data-k="up" data-repeat aria-label="Up">&#9650;</button>
<button class="left" data-k="left" data-repeat aria-label="Left">&#9664;</button>
<button class="ok" data-k="ok" aria-label="OK">OK</button>
<button class="right" data-k="right" data-repeat aria-label="Right">&#9654;</button>
<button class="down" data-k="down" data-repeat aria-label="Down">&#9660;</button>
</div>
<div class="row">
<button data-k="back" aria-label="Back">&#8617;</button>
<button data-k="menu" aria-label="Menu">&#9776;</button>
<button data-k="info" aria-label="Info">&#9432;</button>
</div>
<div class="row">
<button data-k="rewind" data-repeat aria-label="Rewind">&#9194;</button>
<button data-k="playPause" aria-label="Play or pause">&#9199;</button>
<button data-k="forward" data-repeat aria-label="Fast forward">&#9193;</button>
</div>''', script: '''<script>
const status = document.getElementById('status');
const target = location.pathname.replace(/\\/\$/, '') + '/key';
let failures = 0;
function send(k) {
  if (navigator.vibrate) navigator.vibrate(8);
  fetch(target, {method: 'POST', headers: {'content-type': 'application/json'}, body: JSON.stringify({k}), keepalive: true})
    .then(r => {
      if (!r.ok) throw new Error(r.status);
      failures = 0;
      status.textContent = 'Connected';
      status.className = '';
    })
    .catch(() => {
      failures++;
      status.textContent = failures > 1 ? 'TV not reachable' : 'Retrying';
      status.className = 'bad';
    });
}
for (const b of document.querySelectorAll('button[data-k]')) {
  let delay = null, timer = null;
  const stop = () => {
    clearTimeout(delay);
    clearInterval(timer);
    delay = timer = null;
    b.classList.remove('on');
  };
  b.addEventListener('pointerdown', e => {
    e.preventDefault();
    b.classList.add('on');
    send(b.dataset.k);
    if (b.hasAttribute('data-repeat')) delay = setTimeout(() => timer = setInterval(() => send(b.dataset.k), 130), 420);
  });
  for (const ev of ['pointerup', 'pointercancel', 'pointerleave']) b.addEventListener(ev, stop);
  b.addEventListener('contextmenu', e => e.preventDefault());
}
</script>''');
