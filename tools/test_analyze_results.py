"""Tests for the read-only benchmark analysis helpers."""

import tempfile
import shutil
import subprocess
import sys
import unittest
from pathlib import Path

from tools import analyze_results


ROOT = Path(__file__).resolve().parents[1]


class AnalyzeResultsTests(unittest.TestCase):
    def test_loads_committed_benchmark_and_derives_win_column(self):
        frame = analyze_results.load(ROOT / "results")

        self.assertGreater(len(frame), 0)
        self.assertIn("victoria_agente", frame.columns)
        self.assertEqual(
            frame["victoria_agente"].tolist(),
            (frame["ganador"] == "agente").astype(float).tolist(),
        )

    def test_summary_tables_have_expected_dimensions(self):
        frame = analyze_results.load(ROOT / "results")

        by_scenario = analyze_results.table_scenario_by_variable(frame, "tasa_exito")
        per_scenario = analyze_results.table_per_scenario(frame)
        variable_effect = analyze_results.table_variable_effect(frame)

        self.assertGreater(len(by_scenario), 0)
        self.assertEqual(list(by_scenario.columns), [
            name for name in analyze_results.SCENARIO_ORDER if name in by_scenario.columns
        ])
        self.assertEqual(per_scenario.index.names, ["escenario", "config"])
        self.assertIn("tasa_exito", variable_effect.columns)

    def test_missing_benchmark_file_has_actionable_error(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaisesRegex(SystemExit, "File not found"):
                analyze_results.load(Path(folder))

    def test_missing_required_column_has_actionable_error(self):
        with tempfile.TemporaryDirectory() as folder:
            results = Path(folder)
            (results / "benchmark.csv").write_text("ganador\nagente\n", encoding="utf-8")

            with self.assertRaisesRegex(SystemExit, "missing required columns"):
                analyze_results.load(results)

    def test_cli_writes_tables_and_charts_to_requested_directory(self):
        with tempfile.TemporaryDirectory() as folder:
            results = Path(folder)
            shutil.copy2(ROOT / "results" / "benchmark.csv", results / "benchmark.csv")
            completed = subprocess.run(
                [sys.executable, str(ROOT / "tools" / "analyze_results.py"),
                 "--results", str(results)],
                capture_output=True,
                text=True,
                check=True,
            )

            self.assertIn("Loaded", completed.stdout)
            for filename in (
                "tabla_escenario_x_variable.csv",
                "tabla_por_escenario.csv",
                "tabla_efecto_variables.csv",
                "tasa_exito_por_escenario.png",
                "victoria_agente_por_escenario.png",
            ):
                with self.subTest(filename=filename):
                    self.assertTrue((results / filename).is_file())


if __name__ == "__main__":
    unittest.main()
