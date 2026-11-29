import hashlib
import json
from pathlib import Path
import runpy
import tempfile
import unittest

import numpy as np
from PIL import Image

G=runpy.run_path(str(Path(__file__).with_name("Porta-Visual.py")))

class GateTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name)
        self.ref=np.random.default_rng(12).integers(30,210,(160,240),dtype=np.uint8)
        Image.fromarray(self.ref).save(self.root/"ref.png")
        self.spec={"schema":1,"purpose":"exploration","humanVerifiedControl":True,
            "controlEvidence":"synthetic fixture only","image":"ref.png",
            "imageSha256":G["digest"](self.root/"ref.png"),"size":[240,160],
            "rois":[{"name":"g1","kind":"geometry","box":[0,0,64,64]},
                    {"name":"g2","kind":"geometry","box":[120,0,184,64]},
                    {"name":"pose","kind":"pose","box":[80,80,144,144]}]}
        self.manifest=self.root/"anchor.json"
        self.save_spec()
    def save_spec(self):
        self.manifest.write_text(json.dumps(self.spec),encoding="utf-8")
    def check(self,arr):
        path=self.root/"candidate.png"
        Image.fromarray(arr).save(path)
        return G["evaluate"](self.manifest,path)
    def test_same(self):
        self.assertTrue(self.check(self.ref)["pass"])
    def test_small_exposure_change(self):
        self.assertTrue(self.check(self.ref+5)["pass"])
    def test_brightness_rejection(self):
        self.assertFalse(self.check(self.ref+20)["pass"])
    def test_shift_rejection(self):
        self.assertFalse(self.check(np.roll(self.ref,8,axis=1))["pass"])
    def test_pose_rejection(self):
        a=self.ref.copy();a[80:144,80:144]=0
        self.assertFalse(self.check(a)["pass"])
    def test_requires_verified_control(self):
        self.spec["humanVerifiedControl"]=False;self.save_spec()
        with self.assertRaises(ValueError):G["load_anchor"](self.manifest)
    def test_hash_mismatch(self):
        self.spec["imageSha256"]="0"*64;self.save_spec()
        with self.assertRaises(ValueError):G["load_anchor"](self.manifest)
    def test_wrong_dimensions(self):
        with self.assertRaises(ValueError):self.check(self.ref[:100])
    def test_rejects_missing_pose(self):
        self.spec["rois"][2]["kind"]="geometry";self.save_spec()
        with self.assertRaises(ValueError):G["load_anchor"](self.manifest)
    def test_rejects_featureless_roi(self):
        self.ref[:64,:64]=50
        Image.fromarray(self.ref).save(self.root/"ref.png")
        self.spec["imageSha256"]=G["digest"](self.root/"ref.png");self.save_spec()
        with self.assertRaises(ValueError):G["load_anchor"](self.manifest)

if __name__=="__main__":unittest.main()
