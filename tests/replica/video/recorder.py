"""Record a page in headless Chrome via the DevTools screencast (no screen capture, nothing of the user's desktop).
usage: recorder.py <url> <session_json_file> <out_dir> <stop_flag_file> [max_seconds]
Writes out_dir/NNNNN.jpg plus out_dir/frames.json ([[file, timestamp], ...])."""
import base64, json, os, socket, struct, subprocess, sys, time, urllib.request

URL, SESSION_FILE, OUT, STOP = sys.argv[1:5]
MAX = float(sys.argv[5]) if len(sys.argv) > 5 else 600
PORT = 9333
os.makedirs(OUT, exist_ok=True)
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
prof = os.path.join(OUT, '..', 'chrome-profile')  # throwaway profile, never the user's Chrome
proc = subprocess.Popen([CHROME, '--headless=new', '--remote-debugging-port=%d' % PORT, '--user-data-dir=' + prof,
                         '--no-first-run', '--no-default-browser-check', '--hide-scrollbars', '--window-size=1440,900', 'about:blank'],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

for _ in range(60):
    try:
        tabs = json.load(urllib.request.urlopen('http://127.0.0.1:%d/json' % PORT)); break
    except Exception: time.sleep(0.25)
page = [t for t in tabs if t['type'] == 'page'][0]
ws_url = page['webSocketDebuggerUrl']

# ── minimal websocket client (RFC 6455), enough for CDP ──
host, rest = ws_url[len('ws://'):].split('/', 1)
h, p = host.split(':')
sock = socket.create_connection((h, int(p)))
key = base64.b64encode(os.urandom(16)).decode()
sock.sendall(('GET /%s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
              'Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n' % (rest, host, key)).encode())
buf = b''
while b'\r\n\r\n' not in buf: buf += sock.recv(4096)
buf = buf.split(b'\r\n\r\n', 1)[1]

def send(obj):
    data = json.dumps(obj).encode(); mask = os.urandom(4)
    hdr = bytearray([0x81]); n = len(data)
    if n < 126: hdr.append(0x80 | n)
    elif n < 65536: hdr.append(0x80 | 126); hdr += struct.pack('>H', n)
    else: hdr.append(0x80 | 127); hdr += struct.pack('>Q', n)
    sock.sendall(bytes(hdr) + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

def readn(n):
    global buf
    while len(buf) < n:
        c = sock.recv(1 << 20)
        if not c: raise EOFError
        buf += c
    out, buf = buf[:n], buf[n:]; return out

def recv():
    msg = b''
    while True:
        b0, b1 = readn(2); n = b1 & 0x7f
        if n == 126: n = struct.unpack('>H', readn(2))[0]
        elif n == 127: n = struct.unpack('>Q', readn(8))[0]
        msg += readn(n)
        if b0 & 0x80: return json.loads(msg)

_id = [0]
def cmd(method, **params):
    _id[0] += 1; send({'id': _id[0], 'method': method, 'params': params}); want = _id[0]
    while True:
        m = recv()
        if m.get('id') == want: return m.get('result')
        handle(m)

frames = []
def handle(m):
    if m.get('method') == 'Page.screencastFrame':
        pr = m['params']; fn = '%05d.jpg' % len(frames)
        open(os.path.join(OUT, fn), 'wb').write(base64.b64decode(pr['data']))
        frames.append([fn, pr['metadata']['timestamp']])
        send({'id': 0, 'method': 'Page.screencastFrameAck', 'params': {'sessionId': pr['sessionId']}})

cmd('Page.enable'); cmd('Runtime.enable')
W, H = int(os.environ.get('REC_W', 1440)), int(os.environ.get('REC_H', 900))
cmd('Emulation.setDeviceMetricsOverride', width=W, height=H, deviceScaleFactor=1, mobile=False)
origin = URL.split('/league')[0]
cmd('Page.navigate', url=origin + '/favicon.svg'); time.sleep(1)
sess = open(SESSION_FILE).read()
cmd('Runtime.evaluate', expression="localStorage.setItem('sef_session', %s); localStorage.setItem('sef_default_tab','draft'); 'ok'" % json.dumps(sess))
cmd('Page.navigate', url=URL)
time.sleep(3)
# The local replica has no realtime socket, so the page would fall back to its 4s poll.
# Nudge it the way a realtime push would (its own wake handler reloads the room), so the
# recording shows bids as they land, like the live site does.
cmd('Runtime.evaluate', expression="setInterval(()=>document.dispatchEvent(new Event('visibilitychange')),600); 'ok'")
# Test-driver hooks: confirm() dialogs auto-accept (a headless page can't click them), and a
# few helpers the demo script uses to tap real buttons and type into real inputs.
UI = r'''
window.confirm=()=>true;
window.__sfxLog=[];window.__sfx=k=>window.__sfxLog.push([k,performance.timeOrigin+performance.now()]);
window.__ui={
  btn(t){const b=[...document.querySelectorAll('button')].find(x=>!x.disabled&&x.textContent.replace(/\s+/g,' ').includes(t));if(b){b.scrollIntoView({block:'center',behavior:'smooth'});setTimeout(()=>b.click(),450);return true;}return false;},
  sel(q){const b=document.querySelector(q);if(b&&!b.disabled){b.click();return true;}return false;},
  type(ph,v){const i=[...document.querySelectorAll('input')].find(x=>(x.placeholder||'').includes(ph));if(!i)return false;i.focus();const set=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;let k=0;const step=()=>{k++;set.call(i,v.slice(0,k));i.dispatchEvent(new Event('input',{bubbles:true}));if(k<v.length)setTimeout(step,90);};step();return true;},
  top(q){const e=document.querySelector(q);if(e)window.scrollTo({top:e.getBoundingClientRect().top+scrollY-12,behavior:'smooth'});},
  scrollTo(y){window.scrollTo({top:y,behavior:'smooth'});},
  openAdmin(){const open=[...document.querySelectorAll('button')].some(b=>/Pause draft|Resume draft|End draft|Cancel this auction/.test(b.textContent));if(!open)this.btn('ADMIN CONTROLS');},
};'ok'
'''
cmd('Runtime.evaluate', expression=UI)
cmd('Page.startScreencast', format='jpeg', quality=88, everyNthFrame=1)
import select
t0 = time.time()
CMDS = OUT.rstrip('/') + '.cmd'
done_cmds = 0
while time.time() - t0 < MAX and not os.path.exists(STOP):
    # commands from the demo script: one JS expression per line, run in the page
    if os.path.exists(CMDS):
        lines = open(CMDS).read().splitlines()
        for line in lines[done_cmds:]:
            _id[0] += 1; send({'id': _id[0], 'method': 'Runtime.evaluate', 'params': {'expression': line}})
        done_cmds = len(lines)
    # only start reading a message once bytes are waiting, then read it whole
    if not buf and not select.select([sock], [], [], 0.2)[0]: continue
    try: handle(recv())
    except EOFError: break
try: cmd('Page.stopScreencast')
except Exception: pass
# the page's sound log + recipes, so the soundtrack can be rebuilt offline (build_audio.py)
try:
    res = cmd('Runtime.evaluate', expression="JSON.stringify({log:window.__sfxLog||[],sfx:window.__DRAFT_SFX||{}})", returnByValue=True)
    open(os.path.join(OUT, 'sfx.json'), 'w').write(res['result']['value'])
except Exception as e:
    print('sfx log not saved:', e)
json.dump(frames, open(os.path.join(OUT, 'frames.json'), 'w'))
proc.terminate()
print('frames', len(frames), 'seconds', round(time.time() - t0, 1))
