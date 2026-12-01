from __future__ import annotations

import calendar
import tempfile
import unittest
from datetime import date
from pathlib import Path
from unittest.mock import patch

from openpyxl import load_workbook

from timesheet_app.excel.generator import generate_timesheet_batch, generate_timesheet_xlsx
from timesheet_app.models import ProfileConfig, TimesheetRecord


def row_for_day(day: date) -> int:
    return 6 + day.day


def total_row_for_month(day: date) -> int:
    return 8 + calendar.monthrange(day.year, day.month)[1]


class ExcelGeneratorTest(unittest.TestCase):
    def test_generate_xlsx_with_numeric_total(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 8 * 60 + 30, True),
            TimesheetRecord(date(2026, 6, 9), "Terça-feira", 7 * 60 + 9, True),
            TimesheetRecord(date(2026, 6, 7), "Domingo", 0, False),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet_junho_2026.xlsx"
            result = generate_timesheet_xlsx(records, output, profile=ProfileConfig())
            self.assertTrue(output.exists())
            self.assertEqual(result.total_minutes, 15 * 60 + 39)

            wb = load_workbook(output, data_only=False)
            ws = wb["Planilha1"]
            self.assertFalse(ws.sheet_view.showGridLines)
            self.assertEqual(ws.freeze_panes, "A7")
            # Há uma linha por dia do mês; o domingo explicitamente excluído
            # aparece como folga sem horas, e o total fica após o calendário.
            self.assertEqual(ws["A14"].value.strftime("%d/%m/%Y"), "08/06/2026")
            self.assertIsNone(ws["C13"].value)
            self.assertEqual(ws["G13"].value, "(Folga)")
            self.assertEqual(ws["C14"].number_format, "[h]:mm")
            total_cell = ws[f"C{total_row_for_month(date(2026, 6, 1))}"]
            self.assertEqual(total_cell.number_format, "[h]:mm")
            self.assertFalse(isinstance(total_cell.value, str) and total_cell.value.startswith("="))
            self.assertNotEqual(total_cell.data_type, "f")
            # openpyxl pode reler células [h]:mm como timedelta, mas o arquivo não deve conter fórmula.
            if hasattr(total_cell.value, "total_seconds"):
                self.assertEqual(int(total_cell.value.total_seconds() // 60), 15 * 60 + 39)
            else:
                self.assertAlmostEqual(float(total_cell.value) * 24 * 60, 15 * 60 + 39, places=3)



    def test_daily_24_hours_is_displayed_as_24_not_midnight(self) -> None:
        records = [TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 24 * 60, True, "ok")]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet.xlsx"
            generate_timesheet_xlsx(records, output, profile=ProfileConfig())
            wb = load_workbook(output, data_only=True)
            cell = wb["Planilha1"][f"C{row_for_day(date(2026, 6, 8))}"]
            self.assertEqual(cell.number_format, "[h]:mm")
            self.assertTrue(hasattr(cell.value, "total_seconds"))
            self.assertEqual(int(cell.value.total_seconds() // 60), 24 * 60)
            wb.close()

    def test_lists_every_day_and_marks_folga_and_national_holiday(self) -> None:
        records = [
            TimesheetRecord(date(2026, 9, 1), "Terça-feira", 480, True),
            TimesheetRecord(date(2026, 9, 7), "Segunda-feira", 0, True),
            TimesheetRecord(date(2026, 9, 8), "Terça-feira", 0, False),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet.xlsx"
            generate_timesheet_xlsx(records, output, profile=ProfileConfig())
            wb = load_workbook(output, data_only=False)
            ws = wb["Planilha1"]
            self.assertEqual(
                [ws.cell(row, 1).value.day for row in range(7, 37)],
                list(range(1, 31)),
            )
            self.assertIsNone(ws["C8"].value)
            self.assertIsNone(ws["D8"].value)
            self.assertEqual(ws["G13"].value, "(Feriado) Independência do Brasil")
            self.assertEqual(ws["G14"].value, "(Folga)")
            self.assertEqual(ws["C13"].value, None)
            self.assertEqual(ws["C14"].value, None)
            self.assertEqual(ws["G13"].fill.fgColor.rgb[-6:], "F2F5F9")
            self.assertEqual(ws["G14"].fill.fgColor.rgb[-6:], "F2F5F9")
            self.assertEqual(ws["A38"].value, "TOTAL DE HORAS")
            self.assertEqual(ws["A40"].value.endswith("folga / feriado"), True)
            wb.close()

    def test_unresolved_national_holiday_still_blocks_export(self) -> None:
        record = TimesheetRecord(
            date(2026, 9, 7),
            "Segunda-feira",
            0,
            True,
            status="revisar",
        )
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "inválidos ou não resolvidos"):
                generate_timesheet_xlsx(
                    [
                        TimesheetRecord(date(2026, 9, 1), "Terça-feira", 480, True),
                        record,
                    ],
                    Path(tmp) / "timesheet.xlsx",
                    profile=ProfileConfig(),
                )

    def test_worked_national_holiday_keeps_hours_and_adds_label(self) -> None:
        record = TimesheetRecord(
            date(2026, 5, 1),
            "Sexta-feira",
            480,
            True,
            atividade="Deploy",
        )
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet.xlsx"
            generate_timesheet_xlsx([record], output, profile=ProfileConfig())
            wb = load_workbook(output, data_only=True)
            ws = wb["Planilha1"]
            self.assertIsNotNone(ws["C7"].value)
            self.assertEqual(ws["G7"].value, "(Feriado) Dia do Trabalho · Deploy")
            wb.close()

    def test_activity_uses_record_override_then_profile_default(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True, atividade="Deploy"),
            TimesheetRecord(date(2026, 6, 9), "Terça-feira", 480, True),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet.xlsx"
            generate_timesheet_xlsx(
                records, output,
                profile=ProfileConfig(atividade_padrao="Desenvolvimento"),
            )
            wb = load_workbook(output, data_only=True)
            ws = wb["Planilha1"]
            self.assertEqual(ws["G14"].value, "Deploy")
            self.assertEqual(ws["G15"].value, "Desenvolvimento")

    def test_batch_generates_one_file_per_month_and_does_not_overwrite(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True),
            TimesheetRecord(date(2026, 6, 10), "Quarta-feira", 0, False),
            TimesheetRecord(date(2026, 7, 1), "Quarta-feira", 450, True),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            first = generate_timesheet_batch(records, tmp, profile=ProfileConfig())
            second = generate_timesheet_batch(records, tmp, profile=ProfileConfig())
            self.assertEqual(len(first), 2)
            self.assertEqual(len(second), 2)
            self.assertTrue(all(result.output_path.exists() for result in first + second))
            self.assertNotEqual(first[0].output_path, second[0].output_path)
            wb = load_workbook(first[0].output_path, data_only=False)
            self.assertEqual(wb["Planilha1"]["G16"].value, "(Folga)")
            wb.close()

    def test_edited_record_respects_include_false(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 9), "Terça-feira", 7 * 60, True, "ok"),
            TimesheetRecord(date(2026, 6, 10), "Quarta-feira", 8 * 60, False, "editado"),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet_junho_2026.xlsx"
            result = generate_timesheet_xlsx(records, output, profile=ProfileConfig())
            self.assertEqual(result.included_days, 1)
            self.assertEqual(result.total_minutes, 7 * 60)

    def test_user_text_starting_with_equals_is_not_written_as_formula(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True, atividade="=HYPERLINK(\"x\")"),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet.xlsx"
            generate_timesheet_xlsx(
                records,
                output,
                profile=ProfileConfig(colaborador="=1+1"),
            )
            wb = load_workbook(output, data_only=False)
            ws = wb["Planilha1"]
            self.assertEqual(ws["C2"].data_type, "s")
            self.assertEqual(ws["D14"].data_type, "s")
            self.assertEqual(ws["G14"].data_type, "s")
            self.assertEqual(ws["C2"].value, "=1+1")
            self.assertEqual(ws["D14"].value, "=1+1")

    def test_record_above_24_hours_is_rejected_at_export_boundary(self) -> None:
        records = [TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 24 * 60 + 1, True)]
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "acima de 24:00"):
                generate_timesheet_xlsx(records, Path(tmp) / "timesheet.xlsx", profile=ProfileConfig())

    def test_duplicate_included_dates_are_rejected(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True),
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 450, True),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "datas duplicadas"):
                generate_timesheet_xlsx(records, Path(tmp) / "timesheet.xlsx", profile=ProfileConfig())

    def test_export_derives_weekday_from_date(self) -> None:
        records = [TimesheetRecord(date(2026, 6, 8), "Domingo", 480, True)]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet.xlsx"
            generate_timesheet_xlsx(records, output, profile=ProfileConfig())
            wb = load_workbook(output, data_only=True)
            self.assertEqual(wb["Planilha1"]["B14"].value, "Segunda-feira")
            wb.close()

    def test_excel_illegal_control_characters_are_sanitized(self) -> None:
        records = [TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True, atividade="Deploy\x00ok")]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet.xlsx"
            generate_timesheet_xlsx(records, output, profile=ProfileConfig())
            wb = load_workbook(output, data_only=True)
            self.assertEqual(wb["Planilha1"]["G14"].value, "Deploy ok")
            wb.close()

    def test_atomic_save_preserves_existing_file_on_failure(self) -> None:
        records = [TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True)]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "timesheet.xlsx"
            output.write_bytes(b"arquivo-anterior")

            def broken_save(_self, temp_path) -> None:
                Path(temp_path).write_bytes(b"parcial")
                raise OSError("falha simulada")

            with patch("openpyxl.workbook.workbook.Workbook.save", new=broken_save):
                with self.assertRaises(OSError):
                    generate_timesheet_xlsx(records, output, profile=ProfileConfig())

            self.assertEqual(output.read_bytes(), b"arquivo-anterior")

    def test_batch_rolls_back_on_keyboard_interrupt(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True),
            TimesheetRecord(date(2026, 7, 1), "Quarta-feira", 450, True),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            original = generate_timesheet_xlsx
            calls = 0

            def interrupt_second(month_records, output_path, profile=None):
                nonlocal calls
                calls += 1
                if calls == 2:
                    raise KeyboardInterrupt
                return original(month_records, output_path, profile=profile)

            with patch("timesheet_app.excel.generator.generate_timesheet_xlsx", side_effect=interrupt_second):
                with self.assertRaises(KeyboardInterrupt):
                    generate_timesheet_batch(records, tmp, profile=ProfileConfig())

            self.assertEqual(list(Path(tmp).glob("*.xlsx")), [])

    def test_batch_tracks_reserved_path_before_generation_returns(self) -> None:
        records = [TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True)]
        with tempfile.TemporaryDirectory() as tmp:
            created = []

            def interrupt_after_writing(month_records, output_path, profile=None):
                Path(output_path).write_bytes(b"xlsx-parcial")
                raise KeyboardInterrupt

            with patch("timesheet_app.excel.generator.generate_timesheet_xlsx", side_effect=interrupt_after_writing):
                with self.assertRaises(KeyboardInterrupt):
                    generate_timesheet_batch(records, tmp, profile=ProfileConfig())

            self.assertEqual(created, [])
            self.assertEqual(list(Path(tmp).glob("*.xlsx")), [])

    def test_batch_rolls_back_files_created_before_later_failure(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True),
            TimesheetRecord(date(2026, 7, 1), "Quarta-feira", 450, True),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            original = generate_timesheet_xlsx
            calls = 0

            def fail_second(month_records, output_path, profile=None):
                nonlocal calls
                calls += 1
                if calls == 2:
                    raise OSError("falha no segundo mês")
                return original(month_records, output_path, profile=profile)

            with patch("timesheet_app.excel.generator.generate_timesheet_xlsx", side_effect=fail_second):
                with self.assertRaises(OSError):
                    generate_timesheet_batch(records, tmp, profile=ProfileConfig())

            self.assertEqual(list(Path(tmp).glob("*.xlsx")), [])

    def test_wrong_output_extension_is_rejected(self) -> None:
        records = [TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True)]
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "extensão .xlsx"):
                generate_timesheet_xlsx(records, Path(tmp) / "timesheet.csv")

    def test_batch_does_not_hide_included_value_above_24_hours(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True, "ok"),
            TimesheetRecord(date(2026, 6, 9), "Terça-feira", 24 * 60 + 1, True, "ok"),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "acima de 24:00"):
                generate_timesheet_batch(records, tmp)
            self.assertEqual(list(Path(tmp).glob("*.xlsx")), [])

    def test_incoherent_checked_record_is_rejected_instead_of_silently_filtered(self) -> None:
        records = [
            TimesheetRecord(date(2026, 6, 8), "Segunda-feira", 480, True, "ok"),
            TimesheetRecord(date(2026, 6, 9), "Terça-feira", 450, True, "revisar"),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "marcados para inclusão"):
                generate_timesheet_xlsx(records, Path(tmp) / "timesheet.xlsx")
            with self.assertRaisesRegex(ValueError, "marcados para inclusão"):
                generate_timesheet_batch(records, tmp)


if __name__ == "__main__":
    unittest.main()
