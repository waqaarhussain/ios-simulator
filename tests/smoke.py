#!/usr/bin/env python3
"""Smoke-test real x86Sim + Caddy, without downloading Apple runtimes.
Usage: python3 tests/smoke.py /path/to/x86sim.AppImage /path/to/caddy
"""
import base64
import json
import os
import pathlib
import re
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

repo = pathlib.Path(__file__).resolve().parents[1]
app, caddy = [str(pathlib.Path(s).resolve()) for s in sys.argv[1:3]]
password = 'local-smoke-test-not-a-production-password'
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

def free_port():
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        return sock.getsockname()[1]

def request(url, auth=False, headers=None):
    headers = dict(headers or {})
    if auth:
        headers['Authorization'] = 'Basic ' + base64.b64encode(('waqaar:'+password).encode()).decode()
    try:
        with opener.open(urllib.request.Request(url, headers=headers), timeout=3) as r:
            return r.status, r.read(), r.headers
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read(), exc.headers

def wait_for(url, expected, attempts=100):
    for _ in range(attempts):
        try:
            if request(url)[0] == expected:
                return
        except (OSError, urllib.error.URLError):
            pass
        time.sleep(0.5)
    raise RuntimeError(f'No expected HTTP {expected} on {url}')

with tempfile.TemporaryDirectory(prefix='ios-simulator-smoke-', dir=os.environ.get('SMOKE_TMPDIR')) as tmp:
    root = pathlib.Path(tmp)
    for d in ('home', 'run', 'data', 'cache', 'caddy-home'):
        (root/d).mkdir(mode=0o700)
    hp, cp = free_port(), free_port()
    while hp == cp:
        cp = free_port()
    env = dict(os.environ, HOME=str(root/'home'), XDG_RUNTIME_DIR=str(root/'run'),
               XDG_CONFIG_HOME=str(root/'home'/'.config'), X86SIM_DATA=str(root/'data'),
               X86SIM_CACHE=str(root/'cache'), APPIMAGE_EXTRACT_AND_RUN='1')
    cenv = dict(os.environ, HOME=str(root/'caddy-home'), XDG_CONFIG_HOME=str(root/'caddy-home'/'config'),
                XDG_DATA_HOME=str(root/'caddy-home'/'data'))
    processes = []
    try:
        with (root/'hub.log').open('w') as log:
            hub = subprocess.Popen([app,'serve','run','--listen',f'127.0.0.1:{hp}','--require-token'],
                                   env=env, stdout=log, stderr=subprocess.STDOUT)
        processes.append(hub)
        base = f'http://127.0.0.1:{hp}'
        wait_for(base+'/', 200)
        assert request(base+'/api/me')[0] == 401
        status = subprocess.check_output([app,'serve','status'], env=env, text=True)
        assert f'listening on 127.0.0.1:{hp}' in status
        token = re.search(r'control \(watch and drive\):\s*local\s+http://127\.0\.0\.1:[0-9]+/\?t=([^\s]+)',status).group(1)
        assert len(token)>20
        assert json.loads(request(base+'/api/me?t='+token)[1])['owner']
        print('PASS: real x86Sim hub, owner token and no-token rejection.')
        h = subprocess.check_output([caddy,'hash-password','--bcrypt-cost','10'],input=(password+'\n').encode()).decode().strip()
        config = subprocess.check_output(['bash',str(repo/'install.sh'),'--render-caddy','8.8.8.8',h],text=True)
        p = root/'Caddyfile.public'
        p.write_text(config)
        subprocess.run([caddy,'validate','--config',str(p),'--adapter','caddyfile'],check=True,env=cenv,stdout=subprocess.DEVNULL)
        adapted=json.loads(subprocess.check_output([caddy,'adapt','--config',str(p),'--adapter','caddyfile'], env=cenv))
        issuer=adapted['apps']['tls']['automation']['policies'][0]['issuers'][0]
        assert issuer['profile']=='shortlived' and issuer['module']=='acme'
        print('PASS: exact public-IP TLS configuration validates and selects shortlived ACME.')
        # Local HTTP integration only: public ACME validation requires the real public VPS.
        config=config.replace('https://8.8.8.8',f'http://127.0.0.1:{cp}').replace('127.0.0.1:7380',f'127.0.0.1:{hp}')
        config=re.sub(r'    tls \{.*?\n    \}\n','',config,flags=re.S)
        p=root/'Caddyfile.smoke';p.write_text(config)
        with (root/'caddy.log').open('w') as log:
            proc=subprocess.Popen([caddy,'run','--config',str(p),'--adapter','caddyfile'],env=cenv,stdout=log,stderr=subprocess.STDOUT)
        processes.append(proc)
        proxy=f'http://127.0.0.1:{cp}'
        wait_for(proxy+'/',401)
        assert request(proxy+'/?t='+token)[0]==401
        assert request(proxy+'/api/me',True)[0]==401
        code,body,_=request(proxy+'/api/me?t='+token,True)
        assert code==200 and json.loads(body)['owner']
        print('PASS: both Caddy password and x86Sim token required; authenticated owner API works.')
    finally:
        for proc in reversed(processes):
            proc.terminate()
            try: proc.wait(timeout=10)
            except subprocess.TimeoutExpired: proc.kill();proc.wait()
