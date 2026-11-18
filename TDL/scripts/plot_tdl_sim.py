#!/usr/bin/env python3
"""Plot per-event TDL edge timelines and delays from measure_tdl_sim.py JSON."""

import argparse
import json
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D


PROJECT_DIR = Path(__file__).resolve().parents[1]
DEFAULT_JSON = PROJECT_DIR / "analysis/simulation/tdl_delays.json"
DEFAULT_PLOTS = PROJECT_DIR / "analysis/simulation/plots"
COLORS = ["#2b6cb0", "#c05621", "#2f855a", "#805ad5"]
METRICS = [
    ("event_to_ibuf", "event→IBUF"),
    ("ibuf_to_tap0", "IBUF→tap 0"),
    ("tap0_to_tap479", "tap 0→479"),
    ("sample_clk_to_clk_median", "sample_clk→CLK"),
    ("first_changing_capture_clk_to_out_first", "CLK→out first"),
]


def ns(time_ps, event_ps):
    return None if time_ps is None else (time_ps - event_ps) / 1_000


def plot_event(event, output):
    banks = event["tdls"]
    event_ps = event["event_rise_ps"]
    fig, (timeline, delays) = plt.subplots(
        2, 1, figsize=(13, 9), gridspec_kw={"height_ratios": [1.2, 1]}
    )

    for bank_index in range(4):
        bank = banks[f"TDL{bank_index}"]
        y = 3 - bank_index
        color = COLORS[bank_index]
        ibuf = ns(bank["edges_ps"]["event_in_ibuf_rise"], event_ps)
        tap0 = ns(bank["edges_ps"]["tap0_rise"], event_ps)
        tap479 = ns(bank["edges_ps"]["tap479_rise"], event_ps)
        timeline.hlines(y, 0, tap479 if tap479 is not None else 0, color=color, alpha=0.28)
        if tap0 is not None and tap479 is not None:
            timeline.hlines(y, tap0, tap479, color=color, linewidth=6, alpha=0.35)
        if ibuf is not None:
            timeline.scatter(ibuf, y, marker="D", s=43, color=color, zorder=4)
        if tap0 is not None:
            timeline.scatter(tap0, y, marker=">", s=95, color=color, zorder=5)
        if tap479 is not None:
            timeline.scatter(tap479, y, marker="<", s=95, color=color, zorder=5)
        for capture in bank["captures"]:
            clk = ns(capture["clk_rise_ps"], event_ps)
            source_clk = ns(capture["sample_clk_rise_ps"], event_ps)
            if source_clk is not None:
                timeline.plot(
                    source_clk, y + 0.19, marker="|", markersize=13,
                    color="#777777", linestyle="None", zorder=5,
                )
            timeline.plot(
                clk, y, marker="|", markersize=17,
                color="red" if capture["within_tap_window"] else color,
                linestyle="None", zorder=6,
            )
            first = ns(capture["out_first_change_ps"], event_ps)
            last = ns(capture["out_last_change_ps"], event_ps)
            if first is not None:
                timeline.scatter(first, y - 0.19, marker="o", s=19, color=color, zorder=6)
            if last is not None and last != first:
                timeline.scatter(last, y - 0.19, marker="o", s=19, facecolors="none",
                                 edgecolors=color, zorder=6)
        count = bank["sampling_count_between_taps"]
        changes = bank["out_change_count_between_taps"]
        timeline.annotate(
            f"{count if count is not None else '?'} CLK edges, "
            f"{changes if changes is not None else '?'} out changes",
            xy=(1, y), xycoords=("axes fraction", "data"),
            xytext=(0, 8), textcoords="offset points",
            ha="right", va="center", fontsize=8, color=color,
        )

    timeline.axvline(0, color="black", linewidth=1, linestyle="--")
    timeline.set(
        yticks=[3, 2, 1, 0],
        yticklabels=["TDL0", "TDL1", "TDL2", "TDL3"],
        xlabel="Time after event_in rising edge (ns)",
        title="Signal arrival and capture timeline",
    )
    timeline.set_ylim(-0.55, 3.65)
    timeline.grid(axis="x", alpha=0.25)
    timeline.legend(
        handles=[
            Line2D([], [], marker="D", color="black", linestyle="None", label="event_in_IBUF"),
            Line2D([], [], marker=">", color="black", linestyle="None", label="tap 0 rises"),
            Line2D([], [], marker="<", color="black", linestyle="None", label="tap 479 rises"),
            Line2D([], [], marker="|", color="#777777", linestyle="None", markersize=13,
                   label="sample_clk edge"),
            Line2D([], [], marker="|", color="red", linestyle="None", markersize=13,
                   label="CLK edge inside tap window"),
            Line2D([], [], marker="o", color="black", linestyle="None", label="first out change"),
            Line2D([], [], marker="o", markerfacecolor="none", color="black",
                   linestyle="None", label="last out change"),
        ],
        ncol=3, loc="upper left", fontsize=8,
    )

    bar_width = 0.18
    for bank_index in range(4):
        bank = banks[f"TDL{bank_index}"]
        for metric_index, (field, _) in enumerate(METRICS):
            value = bank["delays_ps"][field]
            if value is None:
                continue
            x = metric_index + (bank_index - 1.5) * bar_width
            delays.bar(
                x, value / 1_000, width=bar_width,
                color=COLORS[bank_index], label=f"TDL{bank_index}" if metric_index == 0 else None,
            )
    delays.set(
        xticks=list(range(len(METRICS))),
        xticklabels=[label for _, label in METRICS],
        ylabel="Delay (ns)",
        title="Rising-edge delays; CLK→out is the first changing capture",
    )
    delays.grid(axis="y", alpha=0.25)
    delays.legend(ncol=4, fontsize=9)
    delays.tick_params(axis="x", labelrotation=12)
    fig.suptitle(f"TDL timing simulation — event {event['index']} at {event_ps / 1_000:.3f} ns")
    fig.tight_layout()
    output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output, dpi=180)
    plt.close(fig)
    print(f"Wrote {output}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=DEFAULT_JSON, help="measurement JSON")
    parser.add_argument(
        "--event", default="all", help="one-based event number, or all (default: all)"
    )
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_PLOTS)
    args = parser.parse_args()
    with args.input.open("r", encoding="utf-8") as stream:
        report = json.load(stream)
    if report.get("schema_version") != 1:
        raise ValueError("Unsupported TDL measurement JSON schema")
    events = report.get("events", [])
    if args.event != "all":
        try:
            selected = int(args.event)
        except ValueError as error:
            raise ValueError("--event must be all or a positive integer") from error
        events = [event for event in events if event["index"] == selected]
        if not events:
            raise ValueError(f"Event {selected} is not present in {args.input}")
    for event in events:
        plot_event(event, args.output_dir / f"event_{event['index']:03d}.png")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        sys.exit(1)
