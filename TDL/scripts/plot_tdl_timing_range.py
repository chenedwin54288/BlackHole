"""Plot a selected TDL timing quantity over an inclusive tap range.

--plot accepts 
  data => event_in
  clock-within => sample_clk  
  clock-across => sample_clk
--tdl accepts 1–`4` or all. 
Use --output path.png to choose the output file.

Examples:
    python plot_tdl_timing_range.py --plot data --tdl 2 --start 230 --end 250
    python plot_tdl_timing_range.py --plot clock-within --tdl all --start 200 --end 280
"""

import argparse
from pathlib import Path

from plot_tdl_timing import ANALYSIS_DIR, load_rows
import matplotlib.pyplot as plt
from matplotlib.ticker import MaxNLocator


PLOT_CHOICES = ("data", "clock-within", "clock-across")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--plot",
        choices=PLOT_CHOICES,
        default="data",
        help=(
            "data: event pin to tap D delay; clock-within: clock arrival "
            "relative to each bank's earliest tap; clock-across: clock "
            "arrival relative to the earliest tap of all banks (default: data)"
        ),
    )
    parser.add_argument(
        "--tdl",
        choices=("all", "1", "2", "3", "4"),
        default="all",
        help="TDL bank to draw, or all four (default: all)",
    )
    parser.add_argument(
        "--start", type=int, default=0, help="first tap, inclusive (default: 0)"
    )
    parser.add_argument(
        "--end", type=int, default=479, help="last tap, inclusive (default: 479)"
    )
    parser.add_argument(
        "--output",
        type=Path,
        help="output image path (.png, .svg, or .pdf); default: TDL/analysis/<selection>.png",
    )
    args = parser.parse_args()
    if not 0 <= args.start <= args.end <= 479:
        parser.error("tap range must satisfy 0 <= --start <= --end <= 479")
    if args.output and args.output.suffix.lower() not in {".png", ".svg", ".pdf"}:
        parser.error("--output must end in .png, .svg, or .pdf")
    return args


def main() -> None:
    args = parse_args()
    banks = load_rows()
    selected_tdls = sorted(banks) if args.tdl == "all" else [int(args.tdl)]
    global_clock_min = min(row[2] for rows in banks.values() for row in rows)

    fig, ax = plt.subplots(figsize=(10, 5))
    for tdl in selected_tdls:
        rows = [row for row in banks[tdl] if args.start <= row[0] <= args.end]
        taps = [row[0] for row in rows]
        if args.plot == "data":
            values = [row[1] for row in rows]
        elif args.plot == "clock-within":
            bank_min = min(row[2] for row in banks[tdl])
            values = [(row[2] - bank_min) * 1000 for row in rows]
        else:
            values = [(row[2] - global_clock_min) * 1000 for row in rows]
        ax.plot(
            taps,
            values,
            linewidth=1.3,
            marker="o" if args.end - args.start <= 30 else None,
            markersize=3,
            label=f"TDL{tdl}",
        )

    labels = {
        "data": ("Event pin to tap D delay (ns)", "Routed event data path"),
        "clock-within": (
            "Within-bank clock skew (ps)",
            "Clock arrival relative to each bank's earliest tap",
        ),
        "clock-across": (
            "Across-bank clock skew (ps)",
            "Clock arrival relative to the earliest tap of all banks",
        ),
    }
    ylabel, title = labels[args.plot]
    ax.set(xlabel="Tap index", ylabel=ylabel, title=title)
    ax.set_xlim(
        args.start - (0.5 if args.start == args.end else 0),
        args.end + (0.5 if args.start == args.end else 0),
    )
    ax.xaxis.set_major_locator(MaxNLocator(integer=True, nbins=11))
    ax.grid(alpha=0.25)
    if args.start <= 239 <= args.end:
        ax.axvline(239, color="black", linestyle="--", linewidth=1, alpha=0.75)
        ax.annotate(
            "tap 239",
            xy=(239, 1),
            xycoords=("data", "axes fraction"),
            xytext=(4, -4),
            textcoords="offset points",
            va="top",
            fontsize=9,
        )
    ax.legend(ncol=min(4, len(selected_tdls)))
    fig.tight_layout()

    output = args.output or ANALYSIS_DIR / (
        f"tdl_{args.plot.replace('-', '_')}_{args.tdl}_{args.start}_{args.end}.png"
    )
    output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output, dpi=180)
    plt.close(fig)
    print(f"Wrote {output}")


if __name__ == "__main__":
    main()
