import json, runpy, tempfile, unittest
from pathlib import Path
import numpy as np
from PIL import Image

M = runpy.run_path(str(Path(__file__).with_name("Comparar-Fitas.py")))
class TapeComparisonTests(unittest.TestCase):
    def fixture(self, root):
        p=root/"run";p.mkdir()
        c=p/"input-tape-control";c.mkdir()
        (c/"active").write_text("epoch_ms=1000\n")
        (c/"done").write_text("done\n")
        tape=root/"tape.txt";tape.write_text("VIC-PADTAPE 1\n0 00000000 00000000 00000000 00000000 00000000 00000000 00000000\nend 100\n")
        sha=M["CORE"]["digest"](tape)
        for name,obj in {
            "rodada.json":{"tapeMode":"Replay","tapeHash":sha,"tapePath":str(tape)},
            "configuracao-efetiva.json":{"tapeMode":"Replay","tapeHash":sha},
            "fita.json":{"mode":"replay","sha256":sha,"collapsed":"0","max_late_ms":"8","events":"1","duration_ms":"100","elapsed_ms":"108"},
            "janela.json":{"start":"1970-01-01T00:00:01+00:00"},
        }.items():
            (p/name).write_text(json.dumps(obj))
        return p
    def test_valid_tape_metadata(self):
        with tempfile.TemporaryDirectory() as d:
            p=self.fixture(Path(d))
            self.assertEqual(M["tape_metadata"](p)[2],[])
    def test_changed_tape_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            p=self.fixture(Path(d))
            (Path(d)/"tape.txt").write_text("different")
            self.assertTrue(M["tape_metadata"](p)[2])
    def test_late_or_collapsed_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            p=self.fixture(Path(d))
            f=p/"fita.json";v=json.loads(f.read_text())
            for k,value in (("collapsed","1"),("max_late_ms","41")):
                orig=v[k];v[k]=value;f.write_text(json.dumps(v))
                self.assertIn("missed or late input events",M["tape_metadata"](p)[2])
                v[k]=orig
    def test_corresponding_captures(self):
        with tempfile.TemporaryDirectory() as d:
            a,b=Path(d)/"a",Path(d)/"b";a.mkdir();b.mkdir()
            rng=np.random.default_rng(12)
            for name in ("varanda-antes.png","varanda-depois.png"):
                data=rng.integers(0,256,size=(200,300),dtype=np.uint8)
                Image.fromarray(data).save(a/name);Image.fromarray(data).save(b/name)
            self.assertTrue(all(x["pass"] for x in M["shots"](a,b).values()))
            Image.fromarray(np.zeros((200,300),dtype=np.uint8)).save(b/"varanda-depois.png")
            self.assertFalse(M["shots"](a,b)["varanda-depois.png"]["pass"])
if __name__=="__main__":unittest.main()
