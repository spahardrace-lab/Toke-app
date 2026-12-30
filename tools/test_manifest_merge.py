"""Проверки слияния манифеста автообновления (без сети и без Google API).

Запуск:  python3 -m unittest tools/test_manifest_merge.py -v
Эти же проверки идут в workflow Tests, поэтому любая правка формата
манифеста видна до сборки APK.
"""
from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import manifest_merge as mm  # noqa: E402

GOOD_URL = mm.download_url("1fUTDxF-ywNaYL8MSuQj0l8uGovByarRz")
BUILD_98 = {
    "version": "1.10.10+98",
    "code": "98",
    "name": "TOKE-1.10.10-98-release.apk",
    "bytes": "44475723",
    "sha256": "ead037b6ff6cd640da3481db776668aef765225039b316eb2880c684a230f236",
    "url": GOOD_URL,
    "fileId": "1fUTDxF-ywNaYL8MSuQj0l8uGovByarRz",
}


def build(code: int, **extra) -> dict:
    entry = {
        "version": f"1.10.10+{code}",
        "code": str(code),
        "name": f"TOKE-1.10.10-{code}-release.apk",
        "bytes": "44000000",
        "sha256": "a" * 64,
        "url": GOOD_URL,
    }
    entry.update(extra)
    return entry


class ParseTest(unittest.TestCase):
    def test_reads_object_and_plain_list(self) -> None:
        wrapped = mm.parse(json.dumps({"builds": [BUILD_98]}))
        self.assertEqual(wrapped[0]["code"], "98")

        plain = mm.parse(json.dumps([BUILD_98]))
        self.assertEqual(plain[0]["version"], "1.10.10+98")

    def test_rejects_html_page_from_drive(self) -> None:
        # Диск на приватный файл отдаёт страницу входа — это не манифест.
        with self.assertRaises(ValueError):
            mm.parse("<html>Войти в аккаунт Google</html>")

    def test_rejects_json_without_builds(self) -> None:
        with self.assertRaises(ValueError):
            mm.parse('{"files": []}')


class MergeTest(unittest.TestCase):
    def test_new_build_goes_first_and_old_stay(self) -> None:
        existing = [build(97), build(96), build(95)]
        merged = mm.merge_builds(existing, build(98))
        self.assertEqual([b["code"] for b in merged], ["98", "97", "96", "95"])

    def test_same_code_replaces_instead_of_duplicating(self) -> None:
        # Пересборка того же номера (пересобрали APK, номер тот же) не должна
        # оставлять в манифесте две записи с разными суммами.
        existing = [build(98, sha256="b" * 64), build(97)]
        merged = mm.merge_builds(existing, build(98, sha256="c" * 64))
        codes = [b["code"] for b in merged]
        self.assertEqual(codes.count("98"), 1)
        self.assertEqual(merged[0]["sha256"], "c" * 64)

    def test_history_is_trimmed(self) -> None:
        existing = [build(code) for code in range(96, 60, -1)]
        merged = mm.merge_builds(existing, build(97))
        self.assertEqual(len(merged), mm.MANIFEST_LIMIT)
        self.assertEqual(merged[0]["code"], "97")
        self.assertNotIn("61", [b["code"] for b in merged])

    def test_missing_code_is_refused(self) -> None:
        with self.assertRaises(ValueError):
            mm.merge_builds([], {"version": "1.10.10+99"})

    def test_garbage_codes_do_not_break_sorting(self) -> None:
        existing = [{"version": "?", "code": "abc"}, build(97)]
        merged = mm.merge_builds(existing, build(98))
        self.assertEqual(merged[0]["code"], "98")
        self.assertEqual(len(merged), 3)


class EntryTest(unittest.TestCase):
    def test_entry_matches_apk_and_is_complete(self) -> None:
        apk = Path(__file__).resolve().parent / "_tmp_test.apk"
        apk.write_bytes(b"TOKE" * 1000)
        try:
            entry = mm.entry_for(apk, "1.10.10+99", "99", GOOD_URL, "someFileId")
            mm.check_entry(entry)  # не должно бросить
            self.assertEqual(entry["bytes"], str(4000))
            self.assertEqual(len(entry["sha256"]), 64)
            self.assertEqual(entry["fileId"], "someFileId")
        finally:
            apk.unlink()

    def test_url_without_confirm_is_refused(self) -> None:
        entry = dict(BUILD_98, url="https://drive.google.com/uc?id=abc")
        with self.assertRaises(ValueError):
            mm.check_entry(entry)

    def test_short_sha_is_refused(self) -> None:
        with self.assertRaises(ValueError):
            mm.check_entry(dict(BUILD_98, sha256="abc"))

    def test_manifest_round_trip(self) -> None:
        text = mm.to_json(mm.merge_builds([build(97)], build(98)),
                           updated="2026-12-27T00:00:00+00:00")
        self.assertIn('"updated"', text)
        again = mm.parse(text)
        self.assertEqual(again[0]["code"], "98")


if __name__ == "__main__":
    unittest.main(verbosity=2)
