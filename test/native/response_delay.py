"""Record fixture command writes and optionally delay their replies."""
import os
import time


class CommandReplies:
    def __init__(self):
        setting = os.environ.get("OTOHA_TEST_DELAY_MS", "0")
        if not setting.isascii() or not setting.isdecimal() or int(setting) > 500:
            raise ValueError("OTOHA_TEST_DELAY_MS must be an integer from 0 through 500")
        self.delay_ms = int(setting)
        self.commands = []
        self.delay_observations_ns = []

    def record(self, command):
        # Called after processing a write, before the handler transmits the reply.
        self.commands.append(command)
        if self.delay_ms:
            start = time.monotonic_ns()
            time.sleep(self.delay_ms / 1000)
            self.delay_observations_ns.append(time.monotonic_ns() - start)

    def verify(self, label, expected):
        assert self.commands == expected, (label, self.commands, expected)
        if self.delay_ms:
            assert len(self.delay_observations_ns) == len(expected), (label, len(self.delay_observations_ns), len(expected))
            assert all(ns >= self.delay_ms * 1_000_000 for ns in self.delay_observations_ns), (label, self.delay_observations_ns)
            print(f"{label} returned {len(expected)} command replies with {self.delay_ms} ms of added delay.")
