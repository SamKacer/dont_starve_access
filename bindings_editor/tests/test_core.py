import tempfile
import unittest
from pathlib import Path

from dst_controls.bindings import BindingConfigError, load_control_map, validate_binding_document
from dst_controls.controls import ControlsBlob, parse_controls_blob
from dst_controls.profile import read_profile, write_profile


class CoreTests(unittest.TestCase):
    def setUp(self):
        self.control_map = load_control_map()

    def test_control_map_has_60_unique_controls_in_both_layouts(self):
        self.assertEqual(len(self.control_map["controls"]), 60)
        for layout in self.control_map["layouts"].values():
            records = layout["records"]
            self.assertEqual(len(records), 60)
            self.assertEqual(len(set(records.values())), 60)

    def test_complete_yaml_required_and_duplicates_are_allowed(self):
        names = [item["name"] for item in self.control_map["controls"]]
        doc = {"version": 1, "bindings": {name: None for name in names}}
        doc["bindings"]["primary"] = "F"
        doc["bindings"]["secondary"] = "F"
        parsed = validate_binding_document(doc, self.control_map)
        self.assertEqual(parsed["primary"], [(70, 0)])
        self.assertEqual(parsed["secondary"], [(70, 0)])

    def test_missing_control_is_rejected(self):
        doc = {"version": 1, "bindings": {}}
        with self.assertRaises(BindingConfigError):
            validate_binding_document(doc, self.control_map)

    def test_multiple_bindings_for_one_control_are_rejected(self):
        names = [item["name"] for item in self.control_map["controls"]]
        doc = {"version": 1, "bindings": {name: None for name in names}}
        doc["bindings"]["move_up"] = ["W", "ArrowUp"]
        with self.assertRaisesRegex(BindingConfigError, "multiple key bindings"):
            validate_binding_document(doc, self.control_map)

    def test_control_blob_round_trip_preserves_opaque_regions(self):
        header = bytes(range(16))
        records = [[(87, 5)], [], [(1000, 0), (1001, 4)]]
        tail = bytes((i * 7) % 256 for i in range(100))
        blob = ControlsBlob(header, records, tail).serialize()
        parsed = parse_controls_blob(blob)
        self.assertEqual(parsed.header, header)
        self.assertEqual(parsed.records, records)
        self.assertEqual(parsed.opaque_tail, tail)
        self.assertEqual(parsed.serialize(), blob)

    def test_profile_wrapper_round_trip(self):
        profile = {"controls": [{"guid": 123, "data": "AQID"}], "other": {"keep": True}}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "profile"
            write_profile(profile, path)
            self.assertEqual(read_profile(path), profile)


if __name__ == "__main__":
    unittest.main()
