"""Plot Vivado's routed event-path and capture-clock delays for four TDLs."""

import csv
import math
from collections import defaultdict
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt


PROJECT_DIR = Path(__file__).resolve().parents[1]
ANALYSIS_DIR = PROJECT_DIR / "analysis"
CSV_PATH = ANALYSIS_DIR / "tdl_timing.csv"
EXPECTED_TDLS = {1, 2, 3, 4}
EXPECTED_TAPS = set(range(480))


def load_rows() -> dict[int, list[tuple[int, float, float]]]:
    banks: dict[int, list[tuple[int, float, float]]] = defaultdict(list)
    with CSV_PATH.open(newline="", encoding="utf-8") as source:
        reader = csv.DictReader(source)
        required = {"tdl", "tap", "data_delay_ns", "clock_delay_ns"}
        if not required.issubset(reader.fieldnames or []):
            raise ValueError(f"{CSV_PATH} is missing required columns: {required}")
        for row in reader:
            tdl = int(row["tdl"])
            tap = int(row["tap"])
            data = float(row["data_delay_ns"])
            clock = float(row["clock_delay_ns"])
            if not (math.isfinite(data) and math.isfinite(clock)):
                raise ValueError(f"Non-finite delay at TDL{tdl} tap {tap}")
            banks[tdl].append((tap, data, clock))

    if set(banks) != EXPECTED_TDLS:
        raise ValueError(f"Expected TDL1..TDL4, found {sorted(banks)}")
    for tdl, rows in banks.items():
        taps = [tap for tap, _, _ in rows]
        if len(taps) != 480 or set(taps) != EXPECTED_TAPS:
            raise ValueError(f"TDL{tdl} must have each tap 0..479 exactly once")
        rows.sort(key=lambda row: row[0])
    return banks


def main() -> None:
    banks = load_rows()
    fig, (clock_ax, global_ax, data_ax) = plt.subplots(
        3, 1, figsize=(11, 10), sharex=True
    )
    global_clock_min = min(row[2] for rows in banks.values() for row in rows)

    for tdl in sorted(banks):
        rows = banks[tdl]
        taps = [row[0] for row in rows]
        clock_ns = [row[2] for row in rows]
        relative_clock_ps = [(value - min(clock_ns)) * 1000 for value in clock_ns]
        data_ns = [row[1] for row in rows]
        clock_ax.plot(taps, relative_clock_ps, linewidth=1, label=f"TDL{tdl}")
        global_ax.plot(
            taps,
            [(value - global_clock_min) * 1000 for value in clock_ns],
            linewidth=1,
            label=f"TDL{tdl}",
        )
        data_ax.plot(taps, data_ns, linewidth=1, label=f"TDL{tdl}")

    clock_ax.set_ylabel("Within-bank skew (ps)")
    clock_ax.set_title("Clock arrival relative to each bank's earliest tap")
    global_ax.set_ylabel("Across-bank skew (ps)")
    global_ax.set_title("Clock arrival relative to the earliest tap of all banks")
    data_ax.set_ylabel("Event pin to tap D (ns)")
    data_ax.set_xlabel("Tap index")
    data_ax.set_title("Routed event data path")
    for ax in (clock_ax, global_ax, data_ax):
        ax.grid(alpha=0.25)
        ax.axvline(239, color="black", linestyle="--", linewidth=1, alpha=0.75)
        ax.text(243, 0.94, "tap 239", transform=ax.get_xaxis_transform(), fontsize=9)
        ax.legend(ncol=4, fontsize=9)
    data_ax.set_xlim(0, 479)

    fig.suptitle("TDL timing from the routed Vivado checkpoint")
    fig.text(
        0.5,
        0.01,
        "Model-based setup timing: max data path and destination clock path. "
        "These are not measured bin widths.",
        ha="center",
        fontsize=9,
    )
    fig.tight_layout(rect=(0, 0.04, 1, 0.96))
    for suffix in ("png", "svg"):
        output = ANALYSIS_DIR / f"tdl_timing.{suffix}"
        fig.savefig(output, dpi=180)
        print(f"Wrote {output}")
    plt.close(fig)


if __name__ == "__main__":
    main()
