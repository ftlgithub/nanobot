"""One-time token exchange and in-memory sessions for the installer WebUI.

The trust boundary is ADR-0002: a single 256-bit token printed on the
terminal is exchanged for an HttpOnly session cookie. Sessions live only in
this process, so stopping the server invalidates all of them.
"""

import secrets
import threading
import time
from typing import Dict, Optional

COOKIE_NAME = "installer_session"

DEFAULT_IDLE_TIMEOUT = 900.0


class Auth:
    """Consumes the launch token exactly once and tracks session ids."""

    def __init__(self, token, idle_timeout: Optional[float] = DEFAULT_IDLE_TIMEOUT, clock=time.monotonic):
        if not token:
            raise ValueError("token must not be empty")
        # Bytes, not str: compare_digest only accepts ASCII str, so a non-ASCII
        # token from the query string would raise TypeError in the handler.
        self._token = token.encode("utf-8")
        self._idle_timeout = idle_timeout
        self._clock = clock
        self._lock = threading.Lock()
        self._consumed = False
        self._sessions: Dict[str, float] = {}

    def exchange(self, token):
        """Consume the launch token and return a new session id, or None.

        compare_digest keeps comparison time independent of the guess, and the
        whole check-and-consume happens under the lock so two concurrent
        requests cannot both win.
        """
        if not token:
            return None
        with self._lock:
            if self._consumed or not secrets.compare_digest(token.encode("utf-8"), self._token):
                return None
            self._consumed = True
            session = secrets.token_urlsafe(32)
            self._sessions[session] = self._clock()
            return session

    def session_valid(self, session):
        """True when the session exists and has not been idle too long."""
        if not session:
            return False
        with self._lock:
            seen = self._sessions.get(session)
            if seen is None:
                return False
            now = self._clock()
            if self._idle_timeout is not None and now - seen > self._idle_timeout:
                del self._sessions[session]
                return False
            self._sessions[session] = now
            return True

    @staticmethod
    def cookie(session):
        """The session cookie; no Secure attribute because the service is HTTP.

        SameSite=Strict is the main CSRF line; ADR-0002 records the accepted
        risk of a plain-HTTP trusted network.
        """
        return "%s=%s; HttpOnly; SameSite=Strict; Path=/" % (COOKIE_NAME, session)
