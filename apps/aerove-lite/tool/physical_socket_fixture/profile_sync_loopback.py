"""Serve only the generated synthetic revisions on loopback, for test hosts."""
from contextlib import contextmanager
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, HTTPServer
from secrets import token_hex
from threading import Condition, Thread
from urllib.parse import urlsplit, urlunsplit

from prepare_profile_update_fixture import EMULATOR_HOST_ALIAS, build, build_emulator


class RevisionState:
    def __init__(self, fixture):
        self._bodies = (fixture["before.yaml"], fixture["after.yaml"])
        self._digests = tuple(sha256(body).hexdigest() for body in self._bodies)
        self._revision = 0
        self._counts = [0, 0]
        self._lock = Condition()

    def snapshot(self):
        with self._lock:
            i = self._revision
            return i, self._bodies[i], self._digests[i]

    def sent(self, revision):
        with self._lock:
            self._counts[revision] += 1
            self._lock.notify_all()

    def wait_sent(self, revision, timeout=2):
        if type(revision) is not int or revision not in (0, 1) or not 0 < timeout <= 2:
            raise ValueError("Invalid revision or wait bound")
        with self._lock:
            return self._lock.wait_for(lambda: self._counts[revision] > 0, timeout)

    def advance(self):
        with self._lock:
            if self._revision != 0 or not self._counts[0]:
                raise ValueError("Advance once, only after a baseline GET was served")
            self._revision = 1

    def receipt(self):
        with self._lock:
            return dict(
                kind="loopback-profile-responses-only",
                revisions=[dict(profileSourceSha256=digest, responses=count)
                           for digest, count in zip(self._digests, self._counts)],
                deviceValidated=False,
                releaseAccepted=False,
            )


def serve(lab_host):
    return _serve(build(lab_host))


@contextmanager
def serve_emulator():
    """Provide host and emulator URLs with the same path and bound revisions."""
    with _serve(build_emulator()) as (host_url, state):
        parts = urlsplit(host_url)
        client_url = urlunsplit((parts.scheme, f"{EMULATOR_HOST_ALIAS}:{parts.port}",
                                 parts.path, "", ""))
        yield host_url, client_url, state


@contextmanager
def _serve(fixture):
    state = RevisionState(fixture)
    path = f"/profile/{token_hex(16)}.yaml"

    class Handler(BaseHTTPRequestHandler):
        def setup(self):
            self.request.settimeout(2)
            super().setup()

        def log_message(self, *_args):
            pass

        def do_GET(self):
            if self.path != path:
                self.send_response(404)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            index, body, digest = state.snapshot()
            self.send_response(200)
            self.send_header("Content-Type", "text/yaml; charset=utf-8")
            self.send_header("Cache-Control", "no-store, max-age=0")
            self.send_header("ETag", f'"{digest}"')
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            try:
                self.wfile.write(body)
                self.wfile.flush()
            except (ConnectionError, TimeoutError):
                return
            state.sent(index)

    # No bind-address argument, no wildcard listener, and no network route to
    # advance the revision. The test coordinator advances it in this process.
    with HTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = Thread(target=server.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}{path}", state
        finally:
            server.shutdown()
            thread.join()
