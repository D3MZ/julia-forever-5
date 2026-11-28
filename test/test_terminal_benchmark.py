"""Regression checks for the PTY measurement decoder; no harness process needed."""

import importlib.util
import os
import pathlib
import threading
import unittest
from unittest import mock

import pyte


path = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "terminal_benchmark.py"
specification = importlib.util.spec_from_file_location("terminal_benchmark", path)
benchmark = importlib.util.module_from_spec(specification)
specification.loader.exec_module(benchmark)

BEGIN = b"\x1b[?2026h"


class PipeTerminal(benchmark.Terminal):
    """Run the production receiver against real pipe reads and ANSI bytes."""

    def __init__(self, width=40, height=8):
        self.master, self.writer = os.pipe()
        self.width, self.height = width, height
        self.screen = pyte.Screen(width, height)
        self.stream = pyte.ByteStream(self.screen)
        self.bytes = bytearray()
        self.pending = bytearray()
        self.query_tail = b""
        self.frames = 0

    def send(self, value):
        os.write(self.writer, value)

    def close(self):
        os.close(self.master)
        os.close(self.writer)


def frame(text):
    return BEGIN + b"\x1b[H\x1b[2K" + text.encode() + benchmark.END


class TerminalMeasurementTest(unittest.TestCase):
    def setUp(self):
        self.terminal = PipeTerminal()
        self.addCleanup(self.terminal.close)

    def test_completed_frame_does_not_acknowledge_a_trailing_partial_frame(self):
        pending = frame("prompt007 submitted")[:-len(benchmark.END)]
        self.terminal.send(frame("CPU sampling") + pending)
        _, completed = self.terminal.receive(timeout=1)
        self.assertEqual(completed, 1)
        self.assertIn("CPU sampling", self.terminal.screen.display[0])
        self.assertNotIn("prompt007", "\n".join(self.terminal.screen.display))
        self.assertEqual(self.terminal.pending, pending)

        self.terminal.send(benchmark.END)
        _, completed = self.terminal.receive(timeout=1)
        self.assertEqual(completed, 1)
        self.assertIn("prompt007 submitted", self.terminal.screen.display[0])
        self.assertEqual(self.terminal.frames, 2)

    def test_fragmented_unicode_and_sync_end_wait_for_the_complete_frame(self):
        payload = frame("CPU 25.0% · 8 cores")
        split = payload.index("·".encode()) + 1
        chunks = (payload[:split], payload[split:-5], payload[-5:-2], payload[-2:])
        for chunk in chunks[:-1]:
            self.terminal.send(chunk)
            _, completed = self.terminal.receive(timeout=1)
            self.assertEqual(completed, 0)
            self.assertFalse("\n".join(self.terminal.screen.display).strip())
        self.terminal.send(chunks[-1])
        _, completed = self.terminal.receive(timeout=1)
        self.assertEqual(completed, 1)
        self.assertIn("CPU 25.0% · 8 cores", self.terminal.screen.display[0])
        self.assertEqual(self.terminal.pending, b"")

    def test_background_frames_cannot_satisfy_a_unique_action_predicate(self):
        background_seen = threading.Event()
        observed = []

        def expected(screen):
            text = "\n".join(screen.display)
            observed.append(text)
            background_seen.set()
            return "prompt019 submitted" in text

        def publish_action():
            if background_seen.wait(timeout=1):
                self.terminal.send(frame("prompt019 submitted"))

        self.terminal.send(frame("CPU 25.0% · 8 cores"))
        publisher = threading.Thread(target=publish_action, daemon=True)
        publisher.start()
        try:
            self.terminal.until(expected, timeout=2)
        finally:
            background_seen.set()
            publisher.join(timeout=1)
        self.assertFalse(publisher.is_alive())
        self.assertEqual(len(observed), 2)
        self.assertNotIn("prompt019 submitted", observed[0])
        self.assertIn("prompt019 submitted", observed[1])

    def test_cursor_coordinates_and_resize_preserve_exact_screen_anchors(self):
        self.terminal.send(BEGIN + b"\x1b[2J\x1b[HHistory row 1\x1b[6;1H> " + "界x".encode() + b"\x1b[8;1HReady" + benchmark.END)
        self.terminal.receive(timeout=1)
        self.assertTrue(self.terminal.screen.display[0].startswith("History row 1"))
        self.assertTrue(self.terminal.screen.display[-3].startswith("> 界x"))
        self.assertEqual(self.terminal.screen.buffer[5][4].data, "x")
        self.assertTrue(self.terminal.screen.display[-1].startswith("Ready"))

        self.terminal.screen.resize(lines=12, columns=24)
        self.terminal.send(BEGIN + b"\x1b[2J\x1b[HHistory row 40\x1b[10;1H> resized\x1b[12;1HComplete" + benchmark.END)
        self.terminal.receive(timeout=1)
        self.assertEqual((self.terminal.screen.lines, self.terminal.screen.columns), (12, 24))
        self.assertTrue(self.terminal.screen.display[0].startswith("History row 40"))
        self.assertTrue(self.terminal.screen.display[-3].startswith("> resized"))
        self.assertTrue(self.terminal.screen.display[-1].startswith("Complete"))
        self.assertNotIn("Ready", "\n".join(self.terminal.screen.display))

    def test_resize_cannot_use_clear_screen_from_an_unflushed_frame(self):
        self.terminal.send(BEGIN + b"\x1b[2J\x1b[5;1HMessage\x1b[8;1HEnter send" + benchmark.END)
        self.terminal.receive(timeout=1)
        pending = BEGIN + b"\x1b[2J\x1b[3;1HMessage\x1b[4;1H> resized\x1b[6;1HEnter send"

        def deliver_resize(condition):
            # Shrinking pyte retains the footer: these anchors alone cannot
            # distinguish the old layout from the app's new completed frame.
            self.assertTrue(self.terminal.screen.display[-4].startswith("Message"))
            self.assertTrue(self.terminal.screen.display[-1].startswith("Enter"))
            self.terminal.send(frame("CPU updating") + pending)
            self.terminal.receive(timeout=1)
            self.assertFalse(condition(self.terminal.screen))
            self.terminal.send(benchmark.END)
            received, _ = self.terminal.receive(timeout=1)
            self.assertTrue(condition(self.terminal.screen))
            return received

        with mock.patch.object(benchmark.fcntl, "ioctl", return_value=0), mock.patch.object(self.terminal, "until", side_effect=deliver_resize):
            result = self.terminal.resize(30, 6)
        self.assertEqual(result["action"], "resize_30x6")


if __name__ == "__main__":
    unittest.main()
