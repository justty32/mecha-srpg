"""Observe only the owned page and related workers, including PWA reattachments."""
import re
import time
from scanner import engine_failures


class Observer:
    def __init__(self, client, page_id, app_base):
        self.client = client
        self.page_id = page_id
        self.app_base = app_base
        self.origin = app_base.split('/mecha-srpg/')[0]
        self.sessions = {}
        self.page_session = None
        self.lifecycle = []

    def _local(self, url):
        return url.startswith(self.app_base) or url.startswith('blob:' + self.origin + '/')

    def event(self, event):
        method, params = event.get('method'), event.get('params', {})
        session = event.get('sessionId')
        if method == 'Target.attachedToTarget':
            target, child = params['targetInfo'], params['sessionId']
            parent = self.sessions.get(session, {})
            is_page = target['targetId'] == self.page_id
            if not is_page and not parent.get('active'):
                return
            if not is_page and target['url'] and not self._local(target['url']):
                return
            self.sessions[child] = dict(targetId=target['targetId'], type=target['type'],
                                        url=target['url'], active=True, contexts=set(),
                                        runtime=False, parent=session)
            if is_page:
                if self.page_session and self.page_session != child:
                    self.sessions[self.page_session]['active'] = False
                self.page_session = child
                try:
                    self.client.call('ServiceWorker.enable', session=child)
                except RuntimeError as error:
                    self.sessions[child]['serviceWorkerDomainError'] = str(error)
            try:
                self.client.call('Runtime.enable', session=child)
                self.sessions[child]['runtime'] = True
            except RuntimeError:
                if target['type'] != 'worklet':
                    raise
            if target['type'] in ('page', 'worker'):
                try:
                    self.client.call('Target.setAutoAttach', {'autoAttach': True,
                                     'waitForDebuggerOnStart': False, 'flatten': True}, child)
                except RuntimeError as error:
                    self.sessions[child]['autoAttachError'] = str(error)
        elif method == 'Target.targetInfoChanged':
            for value in self.sessions.values():
                if value['targetId'] == params['targetInfo']['targetId']:
                    value['url'] = params['targetInfo']['url']
        elif method == 'Target.detachedFromTarget' and params.get('sessionId') in self.sessions:
            self.sessions[params['sessionId']]['active'] = False
        elif method in ('ServiceWorker.workerRegistrationUpdated', 'ServiceWorker.workerVersionUpdated'):
            for item in params.get('registrations', params.get('versions', [])):
                if self._local(item.get('scopeURL', item.get('scriptURL', ''))):
                    self.lifecycle.append(dict(method=method, received_monotonic=time.monotonic(), value=item))
        elif session in self.sessions:
            contexts = self.sessions[session]['contexts']
            if method == 'Runtime.executionContextCreated':
                contexts.add(params['context']['id'])
            elif method == 'Runtime.executionContextDestroyed':
                contexts.discard(params['executionContextId'])
            elif method == 'Runtime.executionContextsCleared':
                contexts.clear()

    def refresh(self, targets):
        by_id = {target['targetId']: target for target in targets}
        for value in self.sessions.values():
            if value['targetId'] in by_id:
                value['url'] = by_id[value['targetId']]['url']

    def owned(self, event, readiness_only=False):
        value = self.sessions.get(event.get('sessionId'))
        if not value or not value['active'] or not value['runtime'] or not self._local(value['url']):
            return False
        ancestor = value
        while ancestor.get('parent') in self.sessions:
            ancestor = self.sessions[ancestor['parent']]
            if not ancestor['active']:
                return False
        if readiness_only and value['type'] not in ('page', 'worker'):
            return False
        context = event.get('params', {}).get('executionContextId')
        return context is None or context in value['contexts']

    def summary(self):
        return {key: dict(value, contexts=sorted(value['contexts'])) for key, value in self.sessions.items()}


def console_failure(event):
    if event.get('method') == 'Runtime.exceptionThrown':
        return True
    if event.get('method') != 'Runtime.consoleAPICalled':
        return False
    params = event.get('params', {})
    text = ' '.join(str(arg.get('value', arg.get('description', ''))) for arg in params.get('args', []))
    plain = re.sub(r'\x1b\[[0-?]*[ -/]*[@-~]', '', text)
    return params.get('type') == 'error' or bool(re.search(r'SCRIPT ERROR|ERROR:', plain)) or bool(engine_failures(plain))
