"""Per-process safeguards for optional, authenticated model calls."""
from collections import deque
from contextlib import contextmanager
from threading import BoundedSemaphore, Lock
from time import monotonic

from fastapi import HTTPException


class Budget:
    def __init__(self, per_minute, per_hour, total, simultaneous):
        self.minute = per_minute
        self.hour = per_hour
        self.total = total
        self.calls = deque()
        self.lock = Lock()
        self.running = BoundedSemaphore(simultaneous)

    def reserve(self, user: int) -> bool:
        with self.lock:
            now = monotonic()
            while self.calls and self.calls[0][0] <= now - 3600:
                self.calls.popleft()
            if len(self.calls) >= self.total:
                return False
            times = [at for at, uid in self.calls if uid == user]
            if len(times) >= self.hour or (len(times) >= self.minute and times[-self.minute] > now - 60):
                return False
            self.calls.append((now, user))
            return True

    @contextmanager
    def slot(self, user: int):
        if not self.reserve(user) or not self.running.acquire(blocking=False):
            raise HTTPException(429, "Продолжите на устройстве.",
                                headers={"Cache-Control": "no-store", "Retry-After": "60"})
        try:
            yield
        finally:
            self.running.release()


turns = Budget(15, 72, 6000, 6)
reflections = Budget(20, 50, 1500, 4)
reviews = Budget(10, 14, 350, 3)
