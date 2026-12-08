"""Read-only headless Web boot/isolation/worker check on a bare loopback server."""
import argparse
import functools
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import subprocess
import sys
import threading
import time
import urllib.request
from urllib.parse import urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parent))
from cdp import Client
from browser_processes import OwnedProcesses
from ready import parse_ready, valid_ready
from observer import Observer, console_failure

ROOT = Path(__file__).resolve().parents[3]
BUILD = ROOT / '.godot-tools/export-build'
WEB = BUILD / 'web'
PREFIX = '/mecha-srpg'
CHECK = '''(() => ({url:location.href, isolated:crossOriginIsolated,
 sharedArrayBuffer:typeof SharedArrayBuffer === 'function',
 controller:navigator.serviceWorker?.controller?.scriptURL || '',
 controllerState:navigator.serviceWorker?.controller?.state || '',
 status:document.getElementById('status')?.style.display || '',
 statusRemoved:!document.getElementById('status'),
 notice:document.getElementById('status-notice')?.textContent || '',
 canvas:!!document.getElementById('canvas'),
 config:typeof GODOT_CONFIG === 'undefined' ? null : GODOT_CONFIG}))()'''


class BareServer(SimpleHTTPRequestHandler):
    def handle(self):
        try:
            super().handle()
        except (ConnectionResetError, BrokenPipeError):
            pass  # The owned browser may close pending sockets during teardown.

    def log_message(self, *args):
        pass

    def do_CONNECT(self):
        self.send_error(403, 'External connections are disabled')

    def do_GET(self):
        if self.path.startswith(('http:', 'https:')):
            self.send_error(403, 'Proxy forwarding is disabled')
        elif not urlsplit(self.path).path.startswith(PREFIX + '/'):
            self.send_error(404, 'Use the Pages subpath')
        else:
            self.path = self.path[len(PREFIX):]
            super().do_GET()


def readiness(events):
    for event in reversed(events):
        if event.get('method') != 'Runtime.consoleAPICalled':
            continue
        for argument in event.get('params', {}).get('args', []):
            text = str(argument.get('value', ''))
            result = parse_ready(text)
            if result is not None:
                return result
    return None


def browser_path():
    candidates = [Path(os.environ.get('ProgramFiles', 'C:/Program Files')) / 'Google/Chrome/Application/chrome.exe',
                  Path(os.environ.get('ProgramFiles(x86)', 'C:/Program Files (x86)')) / 'Microsoft/Edge/Application/msedge.exe']
    return next((path for path in candidates if path.is_file()), None)


def read_port(port_file, deadline, process):
    while time.monotonic() < deadline and process.poll() is None:
        try:
            lines = port_file.read_text(encoding='ascii').splitlines()
            if len(lines) >= 2:
                if not lines[0].isdigit() or not 0 < int(lines[0]) < 65536:
                    raise ValueError('Invalid owned CDP port')
                if not lines[1].startswith('/devtools/browser/'):
                    raise ValueError('Invalid owned CDP path')
                return lines
        except (FileNotFoundError, PermissionError):
            pass  # Chrome's initial Windows write handle may not yet allow sharing.
        time.sleep(0.1)
    raise TimeoutError('Headless browser did not expose a readable owned CDP port')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--browser', type=Path, default=browser_path())
    parser.add_argument('--timeout', type=int, default=120)
    args = parser.parse_args()
    if args.browser is None or not args.browser.is_file():
        parser.error('An existing Chrome/Edge executable is required; no downloads')
    if not (WEB / 'index.html').is_file():
        parser.error('Export Web release first')
    runtime = BUILD / ('browser-' + time.strftime('%Y%m%d-%H%M%S') + '-' + str(time.time_ns() % 1_000_000_000))
    if runtime.resolve() != runtime:
        raise ValueError('Refusing redirected browser directory')
    runtime.mkdir(parents=True, exist_ok=True)
    profile = runtime / 'profile'
    profile.mkdir()
    env = dict(os.environ)
    for key in ('TMP', 'TEMP', 'TMPDIR', 'APPDATA', 'LOCALAPPDATA', 'XDG_CACHE_HOME', 'XDG_CONFIG_HOME'):
        env[key] = str(runtime)
    server = ThreadingHTTPServer(('127.0.0.1', 0), functools.partial(BareServer, directory=str(WEB)))
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = 'http://127.0.0.1:' + str(server.server_port)
    print('START WEB SERVER PID', os.getpid(), 'ORIGIN', origin, flush=True)
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    app_url = origin + PREFIX + '/index.html?release-smoke=1'
    with opener.open(origin + PREFIX + '/index.html', timeout=5) as response:
        headers = dict(response.headers)
    if any(name.lower() in ('cross-origin-opener-policy', 'cross-origin-embedder-policy') for name in headers):
        raise ValueError('Server must not inject isolation headers')
    command = [str(args.browser), '--headless=new', '--no-first-run', '--no-default-browser-check',
               '--disable-extensions', '--disable-background-networking', '--disable-component-update',
               '--disable-sync', '--metrics-recording-only', '--remote-debugging-address=127.0.0.1',
               '--disable-breakpad', '--disable-crash-reporter', '--dns-prefetch-disable',
               '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1',
               '--remote-debugging-port=0', '--user-data-dir=' + str(profile),
               '--disk-cache-dir=' + str(runtime / 'cache'), '--renderer-process-limit=1',
               '--num-raster-threads=1', '--enable-unsafe-swiftshader', '--use-angle=swiftshader',
               '--proxy-server=' + origin, '--proxy-bypass-list=127.0.0.1', 'about:blank']
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS if os.name == 'nt' else 0
    started = time.monotonic()
    deadline = started + args.timeout
    client = None
    observer = None
    owned = OwnedProcesses()
    evidence = dict(command=command, origin=origin, app_url=app_url, browser_tree_killed=False,
                    bare_server_headers=headers, states=[], success=False)
    log = (runtime / 'browser.log').open('w', encoding='utf-8')
    process = subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT, creationflags=flags)
    evidence['pid'] = process.pid
    print('START WEB BROWSER PID', process.pid, 'TIMEOUT', args.timeout, flush=True)
    try:
        owned.remember([dict(id=process.pid)])
        port_file = profile / 'DevToolsActivePort'
        lines = read_port(port_file, deadline, process)
        client = Client('ws://127.0.0.1:' + lines[0] + lines[1], deadline)
        evidence['browser'] = client.call('Browser.getVersion')
        client.call('Target.setDiscoverTargets', {'discover': True})
        target = client.call('Target.createTarget', {'url': 'about:blank'})['targetId']
        observer = Observer(client, target, origin + PREFIX + '/')
        client.event_handler = observer.event
        session = client.call('Target.attachToTarget', {'targetId': target, 'flatten': True})['sessionId']
        client.call('Runtime.enable', session=session)
        client.call('Page.enable', session=session)
        client.call('Network.enable', session=session)
        client.call('Target.setAutoAttach', {'autoAttach': True, 'waitForDebuggerOnStart': False,
                                            'flatten': True}, session)
        client.call('Page.navigate', {'url': app_url}, session)
        while time.monotonic() < deadline:
            processes = client.call('SystemInfo.getProcessInfo').get('processInfo', [])
            owned.remember(processes)
            evidence['processes'] = processes
            session = observer.page_session or session
            try:
                result = client.call('Runtime.evaluate', {'expression': CHECK, 'returnByValue': True}, session)
            except RuntimeError as error:
                if any(text in str(error) for text in ('context', 'navigated')):
                    time.sleep(0.1)
                    continue
                raise
            state = result.get('result', {}).get('value', {})
            targets = client.call('Target.getTargets').get('targetInfos', [])
            observer.refresh(targets)
            workers = [dict(type=item['type'], url=item['url']) for item in targets
                       if item['type'] in ('worker', 'service_worker')]
            state['workers'] = workers
            own_events = [event for event in client.events if observer.owned(event, readiness_only=True)]
            state['ready'] = readiness(own_events)
            for event in own_events:
                if event.get('method') == 'Runtime.consoleAPICalled':
                    if any('RELEASE_FAILURE ' in str(arg.get('value', ''))
                           for arg in event.get('params', {}).get('args', [])):
                        raise RuntimeError('Release diagnostic reported failure')
            if state['ready'] is not None and not valid_ready(state['ready']):
                raise RuntimeError('Invalid RELEASE_READY proof')
            failures = [event for event in client.events if observer.owned(event) and console_failure(event)]
            if failures:
                evidence['console_failures'] = failures
                raise RuntimeError('Owned Godot console/runtime error')
            if not evidence['states'] or state != evidence['states'][-1]:
                evidence['states'].append(state)
            if (state.get('isolated') and state.get('sharedArrayBuffer')
                    and state.get('controller', '').startswith(origin + PREFIX + '/')
                    and state.get('canvas') and state.get('statusRemoved')
                    and sum(item['type'] == 'worker' for item in workers) >= 8
                    and valid_ready(state.get('ready'))):
                evidence['success'] = True
                break
            time.sleep(0.25)
        evidence['events'] = client.events
        if not evidence['success']:
            raise RuntimeError('Web boot, PWA isolation or pthread worker did not become ready')
        console_errors = [event for event in client.events if observer.owned(event) and console_failure(event)]
        if console_errors:
            evidence['success'] = False
            raise RuntimeError('Web runtime exception; see evidence')
        print('WEB VERIFIED bare-server isolation, 8 workers, real session and accepted background AI job', flush=True)
    except Exception as error:
        evidence['error'] = str(error)
        raise
    finally:
        if client:
            evidence['events'] = client.events
            evidence['observed_sessions'] = observer.summary() if observer else {}
            evidence['service_worker_lifecycle'] = observer.lifecycle if observer else []
            client.event_handler = None
            client.deadline = max(client.deadline, time.monotonic() + 3)  # Cleanup only, never extends the gate.
            try:
                processes = client.call('SystemInfo.getProcessInfo').get('processInfo', [])
                owned.remember(processes)
                evidence['processes'] = processes
                client.call('Browser.close')
            except (OSError, RuntimeError):
                pass
            client.close()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            evidence['browser_tree_killed'] = True
            if os.name == 'nt':
                subprocess.run(['taskkill.exe', '/PID', str(process.pid), '/T', '/F'],
                               creationflags=subprocess.CREATE_NO_WINDOW, check=False,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            else:
                process.kill()
            process.wait()
        log.close()
        evidence['owned_processes'] = owned.finish()
        if any(not item['exited'] for item in evidence['owned_processes']):
            evidence['success'] = False
            evidence['cleanup_error'] = 'Owned Chrome process did not exit'
        server.shutdown()
        server.server_close()
        evidence['elapsed_seconds'] = time.monotonic() - started
        evidence['browser_exit'] = process.returncode
        (runtime / 'evidence.json').write_text(json.dumps(evidence, indent=2), encoding='utf-8')
        print('TERMINAL WEB BROWSER', process.pid, 'EXIT', process.returncode,
              'SUCCESS', evidence['success'], 'EVIDENCE', runtime.relative_to(ROOT), flush=True)
        if evidence.get('cleanup_error'):
            raise RuntimeError(evidence['cleanup_error'])


if __name__ == '__main__':
    main()
