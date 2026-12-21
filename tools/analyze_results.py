#!/usr/bin/env python3
"""Analyzes results/benchmark.csv and generates the report's tables and charts.

Produces the report's two table formats:

  Table 1 - "scenario x variable" for ONE metric, sorted by difficulty.
  Table 2 - per scenario, one row per variable value and one column per
            metric.

It also plots the convergence curves of each configuration.

Usage:
    python tools/analyze_results.py
    python tools/analyze_results.py --results results --metric tasa_exito
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

try:
    import pandas as pd
except ImportError:  # pragma: no cover
    raise SystemExit("Falta pandas. Instalalo con:  pip install pandas matplotlib")

try:
    import matplotlib
    matplotlib.use("Agg")  # no window: it only writes files
    import matplotlib.pyplot as plt
    HAS_PLOTS = True
except ImportError:
    HAS_PLOTS = False
    print("[warning] matplotlib is not installed; tables will be generated but no charts.")


# The report's metrics.
METRICS = {
    "tasa_exito": "Success rate",
    "tiempo_vida_agente_s": "Survival time (s)",
    "dps_agente": "Damage per second",
    "victoria_agente": "Win ratio",
}

# Scenarios sorted by increasing difficulty, from fewer to more opponents.
SCENARIO_ORDER = [
    "s01_A_1v1", "s02_B_1v1", "s03_C_1v1", "s04_humano_1v1",
    "s05_A_varios", "s06_B_varios", "s07_C_varios",
    "s08_mixto_1agente", "s09_mixto_varios", "s10_humano_varios",
    "s11_D_1v1", "s12_escolta", "s13_mixto_sanador",
]

REQUIRED_COLUMNS = {
    "ganador", "variable_barrida", "valor_variable", "escenario",
    "tasa_exito", "tiempo_vida_agente_s", "dps_agente", "fitness",
}


def load(results_dir: Path) -> pd.DataFrame:
    csv_path = results_dir / "benchmark.csv"
    if not csv_path.exists():
        raise SystemExit(
            f"File not found: {csv_path}.\n"
            "Run the benchmark first:\n"
            '  godot --headless --path . res://game/benchmark_runner.tscn -- --repeats 5'
        )
    df = pd.read_csv(csv_path)
    missing = sorted(REQUIRED_COLUMNS.difference(df.columns))
    if missing:
        raise SystemExit(
            f"Invalid CSV in {csv_path}: missing required columns: "
            + ", ".join(missing)
        )
    # Derived metric: the CSV stores the winner as text.
    df["victoria_agente"] = (df["ganador"] == "agente").astype(float)
    return df


def config_label(df: pd.DataFrame) -> pd.Series:
    """Readable label of the configuration: 'variable=valor'."""
    return df["variable_barrida"].astype(str) + "=" + df["valor_variable"].astype(str)


def table_scenario_by_variable(df: pd.DataFrame, metric: str) -> pd.DataFrame:
    """Table 1: rows = configuration, columns = scenario, cells = metric."""
    df = df.copy()
    df["config"] = config_label(df)
    pivot = df.pivot_table(
        index="config", columns="escenario", values=metric, aggfunc="mean"
    )
    cols = [c for c in SCENARIO_ORDER if c in pivot.columns]
    cols += [c for c in pivot.columns if c not in cols]
    return pivot[cols].round(3)


def table_per_scenario(df: pd.DataFrame) -> pd.DataFrame:
    """Table 2: rows = (scenario, configuration), columns = the 4 metrics."""
    df = df.copy()
    df["config"] = config_label(df)
    grouped = df.groupby(["escenario", "config"]).agg(
        corridas=("ganador", "size"),
        ratio_victorias=("victoria_agente", "mean"),
        tiempo_vida_s=("tiempo_vida_agente_s", "mean"),
        dps=("dps_agente", "mean"),
        tasa_exito=("tasa_exito", "mean"),
    )
    return grouped.round(3)


def table_variable_effect(df: pd.DataFrame) -> pd.DataFrame:
    """Marginal effect of each variable, averaged over the 10 scenarios.

    It is the reading that makes an OFAT sweep useful: how much each variable moves
    the needle relative to the base configuration.
    """
    df = df.copy()
    df["config"] = config_label(df)
    agg = df.groupby(["variable_barrida", "valor_variable"]).agg(
        ratio_victorias=("victoria_agente", "mean"),
        tasa_exito=("tasa_exito", "mean"),
        dps=("dps_agente", "mean"),
        tiempo_vida_s=("tiempo_vida_agente_s", "mean"),
        fitness=("fitness", "mean"),
    ).round(3)
    return agg.sort_values("tasa_exito", ascending=False)


def plot_convergence(results_dir: Path, out_dir: Path) -> None:
    if not HAS_PLOTS or not results_dir.exists():
        return
    files = sorted(results_dir.glob("convergencia_*.json"))
    if not files:
        return
    fig, ax = plt.subplots(figsize=(11, 6))
    for f in files:
        try:
            rows = json.loads(f.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            continue
        if not rows:
            continue
        # Generations restart at each curriculum stage; they are
        # concatenated on a continuous axis to see the full progress.
        best = [r["mejor"] for r in rows]
        label = f.stem.replace("convergencia_", "")
        ax.plot(range(len(best)), best, label=label, linewidth=1.4)
    ax.set_xlabel("Cumulative generation (all curriculum stages)")
    ax.set_ylabel("Fitness of the best individual")
    ax.set_title("Convergence by configuration")
    ax.grid(alpha=0.3)
    ax.legend(fontsize=8, ncol=2)
    fig.tight_layout()
    path = out_dir / "convergencia.png"
    fig.savefig(path, dpi=140)
    plt.close(fig)
    print(f"  chart: {path}")


def plot_metric_by_scenario(df: pd.DataFrame, metric: str, out_dir: Path) -> None:
    if not HAS_PLOTS:
        return
    pivot = table_scenario_by_variable(df, metric)
    fig, ax = plt.subplots(figsize=(12, 6))
    pivot.T.plot(ax=ax, marker="o", linewidth=1.3)
    ax.set_xlabel("Scenario (increasing difficulty)")
    ax.set_ylabel(METRICS.get(metric, metric))
    ax.set_title(f"{METRICS.get(metric, metric)} by scenario and configuration")
    ax.grid(alpha=0.3)
    ax.legend(fontsize=8, ncol=2, title="Configuracion")
    plt.setp(ax.get_xticklabels(), rotation=30, ha="right")
    fig.tight_layout()
    path = out_dir / f"{metric}_por_escenario.png"
    fig.savefig(path, dpi=140)
    plt.close(fig)
    print(f"  chart: {path}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results", default="results", help="results folder")
    parser.add_argument("--metric", default="tasa_exito", choices=list(METRICS),
                        help="metric for the scenario x variable table")
    args = parser.parse_args()

    results_dir = Path(args.results)
    out_dir = results_dir          # everything flat in results/, no subfolders
    out_dir.mkdir(parents=True, exist_ok=True)

    df = load(results_dir)
    print(f"Loaded {len(df)} runs from {results_dir/'benchmark.csv'}\n")

    t1 = table_scenario_by_variable(df, args.metric)
    t2 = table_per_scenario(df)
    t3 = table_variable_effect(df)

    for name, table in (("tabla_escenario_x_variable", t1),
                        ("tabla_por_escenario", t2),
                        ("tabla_efecto_variables", t3)):
        csv_path = out_dir / f"{name}.csv"
        table.to_csv(csv_path)
        md_path = out_dir / f"{name}.md"
        md_path.write_text(table.to_markdown(), encoding="utf-8")
        print(f"  table: {csv_path}")

    print(f"\n--- {METRICS[args.metric]} by scenario and configuration ---")
    print(t1.to_string())
    print("\n--- Marginal effect of each variable ---")
    print(t3.to_string())

    plot_convergence(results_dir, out_dir)
    for metric in ("tasa_exito", "victoria_agente"):
        plot_metric_by_scenario(df, metric, out_dir)

    print(f"\nEverything written to {out_dir}")


if __name__ == "__main__":
    main()
