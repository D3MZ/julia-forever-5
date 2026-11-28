"""Fresh-process startup/RSS and key-to-visible-frame measurements through a PTY.

The clock stops when the PTY receives a complete Tachikoma/Pi synchronized
update containing the expected screen state. Emulator paint and photons are
outside this measurement. No network request or real credential is required.
"""

import argparse
import fcntl
import hashlib
import json
import os
import pathlib
import platform
import pty
import re
import select
import shutil
import signal
import statistics
import struct
import subprocess
import tempfile
import termios
import time

import pyte


ROOT = pathlib.Path(__file__).resolve().parents[1]
END = b"\x1b[?2026l"
LEAVE = b"\x1b[?1049l"
PI_VERSION = "1.7.0"


def memory(pid):
    values = dict(line.split(":", 1) for line in pathlib.Path(f"/proc/{pid}/status").read_text().splitlines() if ":" in line)
    return {"rss_bytes": int(values["VmRSS"].split()[0]) * 1024, "peak_rss_bytes": int(values["VmHWM"].split()[0]) * 1024}


def terminalsession():
    os.setsid()
    fcntl.ioctl(0, termios.TIOCSCTTY, 0)


class Terminal:
    def __init__(self, command, directory, environment, width=120, height=36):
        self.master, slave = pty.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", height, width, height * 20, width * 10))
        self.screen = pyte.Screen(width, height)
        self.stream = pyte.ByteStream(self.screen)
        self.bytes = bytearray()
        self.pending = bytearray()
        self.frames = 0
        self.query_tail = b""
        self.started = time.perf_counter_ns()
        self.process = subprocess.Popen(command, cwd=directory, env=environment, stdin=slave, stdout=slave, stderr=slave, preexec_fn=terminalsession)
        os.close(slave)

    def receive(self, timeout=30):
        if not select.select([self.master], [], [], timeout)[0]:
            raise TimeoutError("No terminal output")
        data = os.read(self.master, 262144)
        received = time.perf_counter_ns()
        self.received = received
        if not data:
            raise EOFError("Terminal closed before the expected frame")
        self.bytes.extend(data)
        self.pending.extend(data)
        # Both programs receive identical replies, including fragmented queries.
        width, height = self.screen.columns, self.screen.lines
        replies = {b"\x1b[?u": b"\x1b[?0u", b"\x1b[6n": b"\x1b[1;1R", b"\x1b[16t": b"\x1b[6;20;10t", b"\x1b[14t": f"\x1b[4;{height * 20};{width * 10}t".encode(), b"\x1b[18t": f"\x1b[8;{height};{width}t".encode()}
        queries = self.query_tail + data
        for query, reply in replies.items():
            if any(match.end() > len(self.query_tail) for match in re.finditer(re.escape(query), queries)):
                os.write(self.master, reply)
        self.query_tail = queries[-max(map(len, replies)) + 1:]
        completed = self.pending.count(END)
        self.frames += completed
        if completed:
            through = self.pending.rfind(END) + len(END)
            self.stream.feed(bytes(self.pending[:through]))
            self.pending = self.pending[through:]
        return received, completed

    def until(self, condition, timeout=60):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            received, completed = self.receive(max(0.001, deadline - time.monotonic()))
            if completed and condition(self.screen):
                return received
        raise TimeoutError("Expected screen state did not appear")

    def action(self, name, keys, condition):
        started = time.perf_counter_ns()
        os.write(self.master, keys)
        ended = self.until(condition)
        return {"action": name, "milliseconds": (ended - started) / 1e6}

    def resize(self, width, height):
        self.screen.resize(lines=height, columns=width)
        before = len(self.bytes)
        started = time.perf_counter_ns()
        fcntl.ioctl(self.master, termios.TIOCSWINSZ, struct.pack("HHHH", height, width, height * 20, width * 10))
        ended = self.until(lambda screen: b"\x1b[2J" in self.bytes[before:len(self.bytes) - len(self.pending)] and "Message" in screen.display[-4] and "Enter" in screen.display[-1])
        return {"action": f"resize_{width}x{height}", "milliseconds": (ended - started) / 1e6}

    def leave(self, name, keys):
        before = len(self.bytes)
        started = time.perf_counter_ns()
        os.write(self.master, keys)
        for _ in range(100):
            received, _ = self.receive(timeout=5)
            if LEAVE in self.bytes[before:]:
                return {"action": name, "milliseconds": (received - started) / 1e6, "endpoint": "native alternate-screen exit received"}
        raise TimeoutError("Terminal did not restore the previous screen")

    def idle(self, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if select.select([self.master], [], [], max(0, end - time.monotonic()))[0]:
                self.receive()

    def close(self):
        if self.process.poll() is None:
            os.write(self.master, b"\x03\x03")
            try:
                self.process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                os.killpg(self.process.pid, signal.SIGKILL)
                self.process.wait(timeout=5)
        os.close(self.master)


def summary(values):
    ordered = sorted(values)
    return {"count": len(values), "minimum": min(values), "median": statistics.median(values), "p95": ordered[min(len(ordered) - 1, int(len(ordered) * 0.95))], "maximum": max(values)}


def startup(command, environment, directory, name, output):
    terminal = Terminal(command, directory, environment)
    try:
        ready = terminal.until(lambda screen: "Message" in "\n".join(screen.display) if name == "juliaforever" else "v" + PI_VERSION in "\n".join(screen.display) and any("─" * 20 in line for line in screen.display[-6:]))
        atready = memory(terminal.process.pid)
        echo = terminal.action("startup_input_acknowledgement", b"startupcheck", lambda screen: "startupcheck" in "\n".join(screen.display[-6:]))
        usable = terminal.received
        terminal.idle(0.5)
        settled = memory(terminal.process.pid)
        return {"visible_prompt_ms": (ready - terminal.started) / 1e6, "usable_ms": (usable - terminal.started) / 1e6, "first_input_ms": echo["milliseconds"], "ready_memory": atready, "settled_memory": settled, "frames": terminal.frames}
    finally:
        output.write_bytes(terminal.bytes)
        terminal.close()


def escapes(command, environment, directory, output):
    for name, keys in (("legacy_escape", b"\x1b"), ("kitty_escape", b"\x1b[27u")):
        terminal = Terminal(command, directory, environment)
        try:
            terminal.until(lambda screen: "Message" in "\n".join(screen.display))
            terminal.idle(1.05)  # Outside timing: upstream suppresses startup Escape noise.
            yield terminal.leave(name, keys)
        finally:
            (output / f"{name}.ansi").write_bytes(terminal.bytes)
            terminal.close()


def history_rows(screen):
    return [int(value) for value in re.findall(r"History row (\d+)", "\n".join(screen.display[:-4]))]


def interactions(command, environment, directory, count, output, checkpoint):
    terminal = Terminal(command, directory, environment)
    samples = []
    def action(name, keys, condition):
        sample = terminal.action(name, keys, condition)
        samples.append(sample)
        checkpoint(samples)
        return sample
    try:
        terminal.until(lambda screen: "Message" in "\n".join(screen.display))
        action("first_key", b"z", lambda screen: "> z" in screen.display[-3])
        action("first_delete", b"\x7f", lambda screen: "> z" not in screen.display[-3])
        action("first_menu_open", b"/", lambda screen: "> /agents" in "\n".join(screen.display))
        action("first_menu_down", b"\x1b[B", lambda screen: "> /cancel" in "\n".join(screen.display))
        action("first_menu_up", b"\x1b[A", lambda screen: "> /agents" in "\n".join(screen.display))
        action("first_menu_select", b"\r", lambda screen: "/agents " in screen.display[-3])
        # Clear the selected command using the same backspace path as a user.
        action("clear_command", b"\x7f" * 8, lambda screen: "/agents" not in screen.display[-3])
        before = min(history_rows(terminal.screen))
        action("first_page_up", b"\x1b[5~", lambda screen: bool(history_rows(screen)) and min(history_rows(screen)) < before)
        action("first_home", b"\x1b[H", lambda screen: 1 in history_rows(screen))
        action("first_page_down", b"\x1b[6~", lambda screen: bool(history_rows(screen)) and min(history_rows(screen)) > 1)
        action("first_end", b"\x1b[F", lambda screen: "History row 40" in "\n".join(screen.display[:-4]))
        action("first_session_switch", b"\t", lambda screen: "Worker session" in "\n".join(screen.display[:-4]))
        action("first_session_back", b"\x1b[Z", lambda screen: "History row 40" in "\n".join(screen.display[:-4]))
        for width, height in ((80, 24), (120, 36)):
            samples.append(terminal.resize(width, height))
            checkpoint(samples)
        for index in range(count):
            message = f"prompt{index:03}"
            action(f"type_{index}", message.encode(), lambda screen, message=message: message in screen.display[-3])
            action(f"submit_{index}", b"\r", lambda screen, message=message: message not in screen.display[-3] and message in "\n".join(screen.display[:-4]))
        # The fixture installs CPU via the actual agent Julia tool on this prompt.
        message = "installcpu"
        action("type_cpu_request", message.encode(), lambda screen: message in screen.display[-3])
        action("submit_cpu_request", b"\r", lambda screen: message not in screen.display[-3] and message in "\n".join(screen.display[:-4]))
        terminal.until(lambda screen: re.search(r"\d+(?:\.\d+)?% · \d+ cores", "\n".join(screen.display)) is not None)
        for index in range(count):
            action(f"active_cpu_key_{index}", b"z", lambda screen: "> z" in screen.display[-3])
            action(f"active_cpu_delete_{index}", b"\x7f", lambda screen: "> z" not in screen.display[-3])
            message = f"active{index:03}"
            action(f"active_cpu_type_{index}", message.encode(), lambda screen, message=message: message in screen.display[-3])
            action(f"active_cpu_submit_{index}", b"\r", lambda screen, message=message: message not in screen.display[-3] and message in "\n".join(screen.display[:-4]))
            terminal.idle(0.025)
        terminal.idle(0.3)
        return {"samples": samples, "summary_ms": summary([sample["milliseconds"] for sample in samples]), "memory": memory(terminal.process.pid), "cpu_interval_seconds": 0.02, "active_cpu_action_pacing_seconds": 0.025, "history_messages": 40}
    finally:
        output.write_bytes(terminal.bytes)
        terminal.close()


def combine_traces(output, paths):
    statements = dict.fromkeys(line for path in paths if path.is_file() for line in path.read_text(errors="replace").splitlines() if line)
    output.write_text("".join(line + "\n" for line in statements))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--julia", default=shutil.which("julia"))
    parser.add_argument("--pi", default=shutil.which("pi"))
    parser.add_argument("--sysimage")
    parser.add_argument("--trace-compile", help="Combine production startup and interaction PTY precompile statements; preserve raw traces beside the report")
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--samples", type=int, default=20)
    parser.add_argument("--output", type=pathlib.Path, default=ROOT / "evidence" / "terminal-benchmark.json")
    parser.add_argument("--report-only", action="store_true", help="Preserve measurements without enforcing acceptance; never labels failures as passes")
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps({"schema": 1, "status": "unverified", "acceptance": {}}, indent=2) + "\n")
    assert args.julia and args.pi, "Both Julia and the pinned Pi baseline are required"
    assert args.runs > 0 and args.samples > 0
    command = [args.julia, "--startup-file=no", f"--project={ROOT}", "--threads=4,1"]
    if args.sysimage:
        image = pathlib.Path(args.sysimage).resolve()
        stamp = image.parent / "juliaforever.sources"
        observed = set()
        for line in stamp.read_text().splitlines():
            digest, path = line.split("  ", 1)
            observed.add(path)
            assert hashlib.sha256((ROOT / path).read_bytes()).hexdigest() == digest, f"Stale sysimage: {path}"
        expected = {str(path.relative_to(ROOT)) for path in (ROOT / "src").rglob("*.jl")} | {"Project.toml", "Manifest.toml"}
        assert observed == expected, "System image source file list changed"
        assert (image.parent / "juliaforever.version").read_text().strip() == subprocess.check_output([args.julia, "--version"], text=True).strip(), "System image Julia version changed"
        command.append(f"--sysimage={image}")
    commands = {"juliaforever": [str(ROOT / "bin" / "juliaforever")], "pi": [args.pi, "--offline", "--no-approve"]}
    probe = command.copy()
    traces = {}
    if args.trace_compile:
        trace = pathlib.Path(args.trace_compile).resolve()
        trace.parent.mkdir(parents=True, exist_ok=True)
        traces = {f"startup-{index}": args.output.parent.resolve() / f"startup-juliaforever-{index}.trace.jl" for index in range(args.runs)}
        traces["probe"] = args.output.parent.resolve() / "interactions.trace.jl"
        for path in (trace, *traces.values()):
            path.write_text("")
        probe.append(f"--trace-compile={traces['probe']}")
    probe.append(str(ROOT / "scripts" / "terminal_probe.jl"))
    source = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    dirty = bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True))
    results = {"schema": 1, "status": "unverified", "acceptance": {}, "source": source, "dirty": dirty, "machine": {"platform": platform.platform(), "cpu": platform.processor(), "logical_cpus": os.cpu_count()}, "terminal": {"width": 120, "height": 36, "term": "xterm-256color", "reduced_motion": False}, "commands": commands, "interaction_command": probe, "pi_version": PI_VERSION, "scope": "Fresh process with installed/precompiled dependencies and uncontrolled OS file cache; PTY receive of completed visible frame, not emulator paint or photons", "startup": {"juliaforever": [], "pi": []}}
    if traces:
        results["trace_compile"] = {"combined": str(trace), "inputs": {name: str(path) for name, path in traces.items()}}
    if args.sysimage:
        results["sysimage_sha256"] = hashlib.file_digest(image.open("rb"), "sha256").hexdigest()
        results["sysimage_sources_sha256"] = hashlib.sha256(stamp.read_bytes()).hexdigest()
    def checkpoint(samples):
        results["interactions"] = {"samples": samples, "status": "incomplete"}
        args.output.write_text(json.dumps(results, indent=2) + "\n")
    try:
        with tempfile.TemporaryDirectory(prefix="juliaforever-benchmark-") as workspace:
            environment = {key: value for key, value in os.environ.items() if not any(word in key.upper() for word in ("TOKEN", "SECRET", "API_KEY", "CREDENTIAL", "AUTH"))}
            environment.update(TERM="xterm-256color", COLORTERM="truecolor", PI_OFFLINE="1", PI_CODING_AGENT_DIR=str(pathlib.Path(workspace) / "pi"), JULIA=args.julia, JULIAFOREVER_THREADS="4,1", JULIAFOREVER_SYSIMAGE=str(image) if args.sysimage else "none", JULIAFOREVER_TRACE_COMPILE="", JULIAFOREVER_REDUCED_MOTION="0", TACHIKOMA_GFX="none")
            results["launcher_environment"] = {key: environment[key] for key in ("JULIA", "JULIAFOREVER_THREADS", "JULIAFOREVER_SYSIMAGE", "JULIAFOREVER_TRACE_COMPILE", "JULIAFOREVER_REDUCED_MOTION")}
            version = subprocess.check_output([args.pi, "--version"], env=environment, cwd=workspace, text=True).strip().splitlines()[-1]
            assert version == PI_VERSION, f"Expected Pi {PI_VERSION}, observed {version}"
            results["julia_version"] = subprocess.check_output([args.julia, "--version"], text=True).strip()
            for index in range(args.runs):
                for name in (("pi", "juliaforever") if index % 2 else ("juliaforever", "pi")):
                    startuptrace = traces.get(f"startup-{index}") if name == "juliaforever" else None
                    startup_environment = environment | {"JULIAFOREVER_TRACE_COMPILE": str(startuptrace) if startuptrace else ""}
                    results["startup"][name].append(startup(commands[name], startup_environment, workspace, name, args.output.parent / f"startup-{name}-{index}.ansi"))
                    args.output.write_text(json.dumps(results, indent=2) + "\n")
            results["interactions"] = interactions(probe, environment, workspace, args.samples, args.output.parent / "interactions.ansi", checkpoint)
            args.output.write_text(json.dumps(results, indent=2) + "\n")
            for sample in escapes(command + [str(ROOT / "scripts" / "terminal_probe.jl")], environment, workspace, args.output.parent):
                results["interactions"]["samples"].append(sample)
                args.output.write_text(json.dumps(results, indent=2) + "\n")
            results["interactions"]["summary_ms"] = summary([sample["milliseconds"] for sample in results["interactions"]["samples"]])
    finally:
        if traces:
            combine_traces(trace, traces.values())
    startupvalues = {name: summary([sample["usable_ms"] for sample in samples]) for name, samples in results["startup"].items()}
    memoryvalues = {name: {metric: max(sample["settled_memory"][metric] for sample in samples) for metric in ("rss_bytes", "peak_rss_bytes")} for name, samples in results["startup"].items()}
    results["startup_summary_ms"] = startupvalues
    results["visible_prompt_summary_ms"] = {name: summary([sample["visible_prompt_ms"] for sample in samples]) for name, samples in results["startup"].items()}
    results["startup_memory_maximum"] = memoryvalues
    results["first_input_summary_ms"] = {name: summary([sample["first_input_ms"] for sample in samples]) for name, samples in results["startup"].items()}
    maximum_action = max(results["first_input_summary_ms"]["juliaforever"]["maximum"], results["interactions"]["summary_ms"]["maximum"])
    results["acceptance"] = {"startup_faster_than_pi": startupvalues["juliaforever"]["median"] < startupvalues["pi"]["median"], "resident_memory_less_than_pi": memoryvalues["juliaforever"]["rss_bytes"] < memoryvalues["pi"]["rss_bytes"], "startup_peak_memory_less_than_pi": memoryvalues["juliaforever"]["peak_rss_bytes"] < memoryvalues["pi"]["peak_rss_bytes"], "every_action_under_10ms": maximum_action < 10}
    results["status"] = "passed" if all(results["acceptance"].values()) else "failed"
    args.output.write_text(json.dumps(results, indent=2) + "\n")
    print(json.dumps({"startup_ms": startupvalues, "memory_bytes": memoryvalues, "interaction_ms": results["interactions"]["summary_ms"], "acceptance": results["acceptance"]}, indent=2))
    return 0 if args.report_only or all(results["acceptance"].values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
