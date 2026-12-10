"""Pure Python regressions for the generated-GLB reader on real input.

python3 test-performer-mechanics.py --reference /path/performer.glb
Optional --baseline-reader compares every raw byte and decoded row to the prior
reader. No Blender process, default mutation, or synthetic asset is required.
"""
import argparse
import copy
import hashlib
import importlib.util
import json
from pathlib import Path
import struct
import tempfile
import unittest

ROOT = (Path(__file__).resolve().parents[1] / "performer")
RECORDS = []
COMPARISONS = []


def module(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


def set_path(document, path, value):
    item = document
    for key in path[:-1]:
        item = item[key]
    item[path[-1]] = value


def encode(document, binary):
    data = json.dumps(document, separators=(",", ":")).encode()
    data += b" " * (-len(data) % 4)
    return (struct.pack("<4sII", b"glTF", 2, 28+len(data)+len(binary)) +
            struct.pack("<I4s", len(data), b"JSON") + data +
            struct.pack("<I4s", len(binary), b"BIN\0") + binary)


class ReaderBoundaryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.reader = module(ROOT/"verify-performer-mechanics.py", "strict_reader")
        cls.asset = cls.reader.load_glb(ARGS.reference)
        cls.document, cls.binary = cls.asset
        cls.position = next(i for i, a in enumerate(cls.document["accessors"])
                            if a["componentType"] == 5126 and a["type"] == "VEC3" and "bufferView" in a)
        cls.view = cls.document["accessors"][cls.position]["bufferView"]
        cls.sparse = next(i for i, a in enumerate(cls.document["accessors"]) if "sparse" in a)

    def reject(self, label, index, path=None, value=None):
        document = copy.deepcopy(self.document)
        if path is not None:
            set_path(document, path, value)
        with self.subTest(case=label):
            with self.assertRaises(ValueError) as error:
                self.reader.accessor((document, self.binary), index)
            RECORDS.append({"case": label, "rejected": True, "message": str(error.exception)})

    def test_accessor_index_is_strict_and_bounded(self):
        count = len(self.document["accessors"])
        for index in (-count, -1, True, False, 0.0, "0", count, count+1, None):
            self.reject("accessor-index/"+repr(index), index)

    def test_accessor_schema_is_strict(self):
        prefix = ("accessors", self.position)
        for key, values in (
            ("count", (0, -1, True, False, 1.0, "1", None)),
            ("componentType", (True, False, 5126.0, 5120, 0, "5126", None)),
            ("type", ("INVALID", "", True, [], None)),
            ("normalized", (True, 0, 1.0, None)),
        ):
            for value in values:
                self.reject(key+"/"+repr(value), self.position, prefix+(key,), value)

    def test_accessor_ranges_and_alignment(self):
        item = ("accessors", self.position)
        view = ("bufferViews", self.view)
        for value in (-1, True, False, 0.0, len(self.document["bufferViews"])):
            self.reject("buffer-view/"+repr(value), self.position, item+("bufferView",), value)
        for value in (-1, True, False, 0.0, 1, 2, 3, len(self.binary)):
            self.reject("accessor-offset/"+repr(value), self.position, item+("byteOffset",), value)
        for key, values in (
            ("byteOffset", (-1, True, False, 0.0, 1, 2, 3)),
            ("byteLength", (0, -1, True, False, 12.0, 4)),
            ("buffer", (-1, True, False, 0.0, 1)),
            ("byteStride", (0, -1, True, False, 12.0, 2, 8, 13, 14, 256)),
        ):
            for value in values:
                self.reject("view-"+key+"/"+repr(value), self.position, view+(key,), value)

    def test_sparse_fields_are_strict(self):
        item = ("accessors", self.sparse)
        prefix = item+("sparse",)
        count = self.document["accessors"][self.sparse]["count"]
        for value in (0, -1, True, False, 1.0, count+1, None):
            self.reject("sparse-count/"+repr(value), self.sparse, prefix+("count",), value)
        for value in (5126, 5120, 5122, True, False, 5123.0, "5123", None):
            self.reject("sparse-index-component/"+repr(value), self.sparse,
                        prefix+("indices", "componentType"), value)
        for key in ("indices", "values"):
            for value in (-1, True, False, 0.0, len(self.document["bufferViews"])):
                self.reject("sparse-"+key+"-view/"+repr(value), self.sparse,
                            prefix+(key, "bufferView"), value)
            for value in (-1, True, False, 0.0, 1, len(self.binary)):
                self.reject("sparse-"+key+"-offset/"+repr(value), self.sparse,
                            prefix+(key, "byteOffset"), value)
            view_id = self.document["accessors"][self.sparse]["sparse"][key]["bufferView"]
            self.reject("sparse-"+key+"-stride", self.sparse,
                        ("bufferViews", view_id, "byteStride"), 12)
            self.reject("sparse-"+key+"-view-alignment", self.sparse,
                        ("bufferViews", view_id, "byteOffset"), 1)
        # A sparse accessor with no base view may not point at a phantom byte offset.
        for value in (True, False, 1.0, 4):
            self.reject("without-base-offset/"+repr(value), self.sparse, item+("byteOffset",), value)

    def test_legal_stride_boundaries_and_sparse_count(self):
        # Legal strided views must retain their first actual stored element.
        expected = self.reader.accessor(self.asset, self.position)
        for stride in (12, 16, 252):
            document = copy.deepcopy(self.document)
            document["accessors"][self.position]["count"] = 1
            document["bufferViews"][self.view]["byteStride"] = stride
            raw, rows = self.reader.accessor((document, self.binary), self.position)
            self.assertEqual(raw, expected[0][:12])
            self.assertEqual(rows, expected[1][:1])
            RECORDS.append({"case": "legal-stride/"+str(stride), "accepted": True})
        document = copy.deepcopy(self.document)
        document["accessors"][self.sparse]["sparse"]["count"] = 1
        raw, rows = self.reader.accessor((document, self.binary), self.sparse)
        self.assertEqual(len(rows), document["accessors"][self.sparse]["count"])
        RECORDS.append({"case": "legal-sparse-count/1", "accepted": True})

    def test_container_integer_fields(self):
        paths = [
            (("buffers", 0, "byteLength"), (True, False, 0, -1, 1.0)),
            (("bufferViews", self.view, "buffer"), (True, False, 0.0, -1, 1)),
            (("bufferViews", self.view, "byteOffset"), (True, False, 0.0, -1)),
            (("bufferViews", self.view, "byteLength"), (True, False, 0, -1, 1.0)),
        ]
        with tempfile.TemporaryDirectory(prefix="glb-reader-regression-") as directory:
            path = Path(directory)/"mutated.glb"
            for field, values in paths:
                for value in values:
                    document = copy.deepcopy(self.document)
                    set_path(document, field, value)
                    path.write_bytes(encode(document, self.binary))
                    label = "/".join(map(str, field))+"/"+repr(value)
                    with self.subTest(case=label):
                        with self.assertRaises(ValueError) as error:
                            self.reader.load_glb(path)
                        RECORDS.append({"case": label, "rejected": True, "message": str(error.exception)})

    def test_all_actual_accessors_preserve_raw_and_decoded_values(self):
        baseline = module(ARGS.baseline_reader, "prior_reader") if ARGS.baseline_reader else None
        assets = [ARGS.reference, *ARGS.additional_asset]
        for path in assets:
            actual = self.reader.load_glb(path)
            prior = baseline.load_glb(path) if baseline else actual
            rows = []
            for index in range(len(actual[0]["accessors"])):
                current = self.reader.accessor(actual, index)
                previous = baseline.accessor(prior, index) if baseline else current
                self.assertEqual(current[0], previous[0], (path, index, "raw"))
                self.assertEqual(current[1], previous[1], (path, index, "decoded"))
                rows.append({"index": index, "rawSHA256": hashlib.sha256(current[0]).hexdigest(),
                             "decodedRows": len(current[1]), "rawEqual": True, "decodedEqual": True})
            COMPARISONS.append({"path": str(path), "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                                "accessors": rows, "comparedToPriorReader": baseline is not None})


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--reference", required=True, type=Path)
    parser.add_argument("--baseline-reader", type=Path)
    parser.add_argument("--additional-asset", action="append", type=Path, default=[])
    parser.add_argument("--report", type=Path)
    ARGS = parser.parse_args()
    reference_before = hashlib.sha256(ARGS.reference.read_bytes()).hexdigest()
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(ReaderBoundaryTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    assert hashlib.sha256(ARGS.reference.read_bytes()).hexdigest() == reference_before
    report = {"testsRun": result.testsRun, "failures": len(result.failures), "errors": len(result.errors),
              "success": result.wasSuccessful(), "referenceUnchanged": True,
              "readerSHA256": hashlib.sha256((ROOT/"verify-performer-mechanics.py").read_bytes()).hexdigest(),
              "testSHA256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
              "baselineReaderSHA256": hashlib.sha256(ARGS.baseline_reader.read_bytes()).hexdigest() if ARGS.baseline_reader else None,
              "cases": RECORDS, "actualAssets": COMPARISONS,
              "scope": "Strict generated-GLB reader boundaries and byte/value equivalence; no asset generation or anatomy acceptance."}
    if ARGS.report:
        ARGS.report.write_text(json.dumps(report, indent=2)+"\n")
    print(json.dumps({"success": report["success"], "tests": report["testsRun"],
                      "rejectedCases": sum(r.get("rejected", False) for r in RECORDS),
                      "validBoundaryCases": sum(r.get("accepted", False) for r in RECORDS),
                      "accessorsCompared": {r["path"]: len(r["accessors"]) for r in COMPARISONS}}, indent=2))
    raise SystemExit(not result.wasSuccessful())
