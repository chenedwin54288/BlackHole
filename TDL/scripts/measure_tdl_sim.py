#!/usr/bin/env python3
"""Measure event, clock, carry, and capture timing from an XSim VCD.

Run after sourcing export_tdl_sim_vcd.tcl in Vivado's simulation console.
All comparisons are made in integer femtoseconds; JSON times use picoseconds.
"""

import argparse
import bisect
import json
import re
import statistics
import sys
from pathlib import Path


PROJECT_DIR = Path(__file__).resolve().parents[1]
DEFAULT_VCD = PROJECT_DIR / "analysis/simulation/tdl_waveforms.vcd"
DEFAULT_JSON = PROJECT_DIR / "analysis/simulation/tdl_delays.json"
TIME_UNIT_FS = {
    "fs": 1,
    "ps": 1_000,
    "ns": 1_000_000,
    "us": 1_000_000_000,
    "ms": 1_000_000_000_000,
    "s": 1_000_000_000_000_000,
}
TOP = "/tb_tdl_four_bank"
WIDTH = 480


def out_path_for(bank):
    if bank == 0:
        return f"{TOP}/dut/sum0/u_stage1/out"
    return f"{TOP}/dut/sum{bank}/out"


def as_ps(time_fs):
    """Keep integer picoseconds exact and retain finer VCD resolution."""
    if time_fs is None:
        return None
    if time_fs % 1_000 == 0:
        return time_fs // 1_000
    return time_fs / 1_000


def read_header(stream):
    scopes = []
    paths = {}
    widths = {}
    time_unit_fs = None
    timescale = None
    for line in stream:
        words = line.split()
        if not words:
            continue
        if words[0] == "$scope":
            scopes.append(words[2])
        elif words[0] == "$upscope":
            if not scopes:
                raise ValueError("Unexpected $upscope in VCD header")
            scopes.pop()
        elif words[0] == "$var":
            if len(words) < 6:
                raise ValueError(f"Malformed VCD variable: {line.strip()}")
            width = int(words[2])
            identifier = words[3]
            path = "/" + "/".join([*scopes, words[4]])
            paths[path] = identifier
            if identifier in widths and widths[identifier] != width:
                raise ValueError(f"VCD alias width differs at {path}")
            widths[identifier] = width
        elif words[0] == "$timescale":
            value = "".join(words[1:])
            while "$end" not in value:
                value += "".join(next(stream).split())
            match = re.fullmatch(r"(\d+)(fs|ps|ns|us|ms|s)\$end", value)
            if not match:
                raise ValueError(f"Unsupported VCD timescale: {value}")
            timescale = f"{match[1]}{match[2]}"
            time_unit_fs = int(match[1]) * TIME_UNIT_FS[match[2]]
        elif words[0] == "$enddefinitions":
            break
    if not paths or time_unit_fs is None:
        raise ValueError("VCD has no signal definitions or timescale")
    return paths, widths, time_unit_fs, timescale


def read_changes(stream, identifiers, widths, time_unit_fs):
    traces = {identifier: [] for identifier in identifiers}
    tick = 0
    for line in stream:
        value = line.strip()
        if not value or value.startswith("$"):
            continue
        if value.startswith("#"):
            tick = int(value[1:])
            continue
        if value[0] in "01xXzZ":
            identifier, bits = value[1:], value[0].lower()
        elif value[0] in "bB":
            bits, identifier = value[1:].split(maxsplit=1)
            bits = bits.lower()
        else:
            continue
        if identifier not in traces:
            continue
        width = widths[identifier]
        fill = bits[0] if bits[0] in "xz" else "0"
        bits = bits.rjust(width, fill)
        if len(bits) != width or any(bit not in "01xz" for bit in bits):
            raise ValueError(f"Invalid value for VCD identifier {identifier}")
        trace = traces[identifier]
        if not trace or trace[-1][1] != bits:
            trace.append((tick * time_unit_fs, bits))
    return traces


def rising_edges(trace, bit=None):
    previous = None
    rises = []
    for time_fs, bits in trace:
        value = bits[-1 - bit] if bit is not None else bits
        if previous == "0" and value == "1":
            rises.append(time_fs)
        previous = value
    return rises


def first_in_window(times, start, end):
    index = bisect.bisect_left(times, start)
    if index < len(times) and (end is None or times[index] < end):
        return times[index]
    return None


def value_before(trace, time_fs):
    """Last value strictly before the requested time."""
    index = bisect.bisect_left([row[0] for row in trace], time_fs) - 1
    return trace[index][1] if index >= 0 else None


def describe_out(bits):
    if bits is None:
        return {"ones": None, "unknown_bits": None, "thermometer_like": None}
    unknown = bits.count("x") + bits.count("z")
    ones = bits.count("1")
    # Tap 0 is the rightmost bit of the VCD vector.
    thermometer = None if unknown else bits[::-1] == "1" * ones + "0" * (WIDTH - ones)
    return {"ones": ones, "unknown_bits": unknown, "thermometer_like": thermometer}


def capture_records(event_start, event_end, tap0, tap479, sample_rises, clk_rises, out_trace):
    period = statistics.median_low(
        b - a for a, b in zip(sample_rises, sample_rises[1:])
    )
    context_end = event_end
    if tap479 is not None:
        context_end = min(event_end, tap479 + 2 * period) if event_end is not None else tap479 + 2 * period
    records = []
    for index, clk in enumerate(clk_rises):
        if clk < event_start or (context_end is not None and clk >= context_end):
            continue
        next_clk = clk_rises[index + 1] if index + 1 < len(clk_rises) else None
        if next_clk is None:
            next_clk = context_end
        if next_clk is None:
            next_clk = out_trace[-1][0] + 1 if out_trace else clk + period
        if context_end is not None:
            next_clk = min(next_clk, context_end)
        clock_index = bisect.bisect_right(sample_rises, clk) - 1
        source_clk = sample_rises[clock_index] if clock_index >= 0 else None
        if source_clk is not None and clk - source_clk >= period:
            source_clk = None
        out_changes = [(time_fs, bits) for time_fs, bits in out_trace if clk <= time_fs < next_clk]
        first = out_changes[0][0] if out_changes else None
        last = out_changes[-1][0] if out_changes else None
        settled = out_changes[-1][1] if out_changes else value_before(out_trace, next_clk)
        records.append(
            {
                "sample_clk_rise_ps": as_ps(source_clk),
                "clk_rise_ps": as_ps(clk),
                "sample_clk_to_clk_ps": as_ps(clk - source_clk) if source_clk is not None else None,
                "clk_minus_tap0_ps": as_ps(clk - tap0) if tap0 is not None else None,
                "within_tap_window": tap0 is not None and tap479 is not None and tap0 <= clk <= tap479,
                "out_first_change_ps": as_ps(first),
                "out_last_change_ps": as_ps(last),
                "clk_to_out_first_ps": as_ps(first - clk) if first is not None else None,
                "clk_to_out_last_ps": as_ps(last - clk) if last is not None else None,
                "out_change_count": len(out_changes),
                "out_unknown_change_count": sum(
                    ("x" in bits or "z" in bits) for _, bits in out_changes
                ),
                "out_after_settle": describe_out(settled),
            }
        )
    return records


def analyze(vcd_path):
    with vcd_path.open("r", encoding="ascii", errors="replace") as stream:
        paths, widths, unit_fs, timescale = read_header(stream)
        required = [f"{TOP}/event_in", f"{TOP}/sample_clk"]
        for bank in range(4):
            base = f"{TOP}/dut/u_tdl{bank}"
            required.extend(
                f"{base}/{name}" for name in ("event_in_IBUF", "CLK", "taps_raw", "tap_regs")
            )
            required.append(out_path_for(bank))
        missing = [path for path in required if path not in paths]
        if missing:
            raise ValueError(
                "VCD lacks required signals: " + ", ".join(missing)
                + ". In Vivado, source TDL/scripts/export_tdl_sim_vcd.tcl and rerun."
            )
        for path in required:
            expected = WIDTH if path.endswith(("/taps_raw", "/tap_regs", "/out")) else 1
            if widths[paths[path]] != expected:
                raise ValueError(f"{path} has width {widths[paths[path]]}, expected {expected}")
        traces = read_changes(stream, {paths[path] for path in required}, widths, unit_fs)

    def trace(path):
        return traces[paths[path]]

    events = rising_edges(trace(f"{TOP}/event_in"))
    sample_rises = rising_edges(trace(f"{TOP}/sample_clk"))
    if not events:
        raise ValueError("No known 0-to-1 event_in edge appears in the VCD")
    if len(sample_rises) < 2:
        raise ValueError("At least two sample_clk rising edges are needed")

    report = {
        "schema_version": 1,
        "source_vcd": str(vcd_path.resolve()),
        "vcd_timescale": timescale,
        "time_and_delay_unit": "ps",
        "definition": {
            "delay_sign": "destination rising edge minus source rising edge",
            "capture": "a TDL-local CLK rising edge; out changes occur after capture",
            "out": "decoder out bus; current netlist connects it to tap_regs",
            "tap_index": "0 is the least significant VCD vector bit",
        },
        "events": [],
    }

    for event_index, event_start in enumerate(events):
        next_event = events[event_index + 1] if event_index + 1 < len(events) else None
        event_result = {
            "index": event_index + 1,
            "event_rise_ps": as_ps(event_start),
            "next_event_rise_ps": as_ps(next_event),
            "tdls": {},
        }
        for bank in range(4):
            base = f"{TOP}/dut/u_tdl{bank}"
            ibuf_path = f"{base}/event_in_IBUF"
            clk_path = f"{base}/CLK"
            raw_path = f"{base}/taps_raw"
            out_path = out_path_for(bank)
            regs_path = f"{base}/tap_regs"
            ibuf = first_in_window(rising_edges(trace(ibuf_path)), event_start, next_event)
            tap0_start = ibuf if ibuf is not None else event_start
            tap0 = first_in_window(rising_edges(trace(raw_path), bit=0), tap0_start, next_event)
            tap479 = (
                first_in_window(rising_edges(trace(raw_path), bit=479), tap0, next_event)
                if tap0 is not None else None
            )
            clk_rises = rising_edges(trace(clk_path))
            out_trace = trace(out_path)
            captures = capture_records(
                event_start, next_event, tap0, tap479, sample_rises, clk_rises, out_trace
            )
            in_window = (
                [clk for clk in clk_rises if tap0 <= clk <= tap479]
                if tap0 is not None and tap479 is not None else None
            )
            out_window = (
                [row for row in out_trace if tap0 <= row[0] <= tap479]
                if in_window is not None else None
            )
            clock_delays = [
                row["sample_clk_to_clk_ps"] for row in captures
                if row["sample_clk_to_clk_ps"] is not None
            ]
            first_changed = next(
                (row for row in captures if row["out_change_count"] > 0), None
            )
            issues = []
            if ibuf is None:
                issues.append("event_in_IBUF rising edge missing before the next event")
            if tap0 is None:
                issues.append("taps_raw[0] rising edge missing before the next event")
            if tap479 is None:
                issues.append("taps_raw[479] rising edge missing before the next event")
            event_result["tdls"][f"TDL{bank}"] = {
                "signals": {
                    "event_in_ibuf": ibuf_path,
                    "clk": clk_path,
                    "taps_raw": raw_path,
                    "out": out_path,
                    "tap_regs": regs_path,
                },
                "out_matches_tap_regs": out_trace == trace(regs_path),
                "edges_ps": {
                    "event_in_ibuf_rise": as_ps(ibuf),
                    "tap0_rise": as_ps(tap0),
                    "tap479_rise": as_ps(tap479),
                },
                "delays_ps": {
                    "event_to_ibuf": as_ps(ibuf - event_start) if ibuf is not None else None,
                    "ibuf_to_tap0": as_ps(tap0 - ibuf) if ibuf is not None and tap0 is not None else None,
                    "tap0_to_tap479": as_ps(tap479 - tap0) if tap0 is not None and tap479 is not None else None,
                    "sample_clk_to_clk_median": statistics.median(clock_delays) if clock_delays else None,
                    "first_changing_capture_clk_to_out_first": (
                        first_changed["clk_to_out_first_ps"] if first_changed else None
                    ),
                    "first_changing_capture_clk_to_out_last": (
                        first_changed["clk_to_out_last_ps"] if first_changed else None
                    ),
                },
                "first_changing_capture_clk_ps": (
                    first_changed["clk_rise_ps"] if first_changed else None
                ),
                "sampling_count_between_taps": len(in_window) if in_window is not None else None,
                "out_change_count_between_taps": len(out_window) if out_window is not None else None,
                "out_unknown_change_count_between_taps": (
                    sum(("x" in bits or "z" in bits) for _, bits in out_window)
                    if out_window is not None else None
                ),
                "captures": captures,
                "issues": issues,
            }
        report["events"].append(event_result)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=DEFAULT_VCD, help="VCD exported by Vivado")
    parser.add_argument("--output", type=Path, default=DEFAULT_JSON, help="output JSON path")
    args = parser.parse_args()
    if not args.input.is_file():
        parser.error(f"VCD not found: {args.input}")
    result = analyze(args.input)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", encoding="utf-8") as stream:
        json.dump(result, stream, indent=2)
        stream.write("\n")
    print(f"Wrote {len(result['events'])} events across four TDLs to {args.output}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        sys.exit(1)
