import json
import runpy
import tempfile
import unittest
from pathlib import Path
import numpy as np
from PIL import Image

M=runpy.run_path(str(Path(__file__).with_name("Comparar-Fitas.py")))
G=M["GATE"]

class GateEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        root=Path(self.tmp.name)
        self.run=root/"run";self.run.mkdir();(self.run/"visual-gate").mkdir()
        im=Image.fromarray(np.random.default_rng(42).integers(0,255,(160,240),dtype=np.uint8))
        ref=root/"anchor.png";im.save(ref)
        self.manifest=root/"anchor.json"
        self.manifest.write_text(json.dumps({"schema":1,"purpose":"exploration","humanVerifiedControl":True,"controlEvidence":"synthetic fixture only","image":"anchor.png","imageSha256":G["digest"](ref),"size":[240,160],
            "rois":[{"name":"g1","kind":"geometry","box":[0,0,64,64]},
                    {"name":"g2","kind":"geometry","box":[120,0,184,64]},
                    {"name":"p1","kind":"pose","box":[80,80,144,144]}]}))
        sha=G["digest"](self.manifest)
        self.put("janela.json",{"start":"1970-01-01T00:00:02+00:00","gateManifestSha256":sha})
        samples=[]
        for i,t in [(1,"1970-01-01T00:00:00.700+00:00"),(2,"1970-01-01T00:00:01.500+00:00")]:
            name=f"sample-{i:03d}.png";p=self.run/"visual-gate"/name;im.save(p)
            samples.append({"file":name,"capturedAt":t,"accepted":True,"report":G["evaluate"](self.manifest,p)})
        (self.run/"varanda-antes.png").write_bytes((self.run/"visual-gate"/samples[-1]["file"]).read_bytes())
        self.gate={"schema":1,"passed":True,"manifestPath":str(self.manifest),"anchorManifestSha256":sha,"approvedFile":samples[-1]["file"],"samples":samples}
        self.put("porta-visual.json",self.gate)
        self.marks=[]
        for t in (4,8):
            name=f"marco-{t:03d}.png";im.save(self.run/name)
            self.marks.append({"file":name,"targetSeconds":t,"beforeMs":1000*t+20,"afterMs":1000*t+150})
        self.put("marcos-fita.json",self.marks)
    def put(self,name,obj):
        (self.run/name).write_text(json.dumps(obj),encoding="utf-8")
    def errors(self):return M["gate_metadata"](self.run,12)[1]
    def test_valid(self):self.assertEqual(self.errors(),[])
    def test_missing_gate(self):
        (self.run/"porta-visual.json").unlink();self.assertTrue(self.errors())
    def test_stale_capture(self):
        self.gate["samples"][-1]["capturedAt"]="1970-01-01T00:00:00.100+00:00"
        self.put("porta-visual.json",self.gate);self.assertTrue(self.errors())
    def test_modified_capture(self):
        Image.new("L",(240,160),0).save(self.run/"visual-gate"/"sample-002.png")
        self.assertTrue(self.errors())
    def test_late_milestone(self):
        self.marks[0]["afterMs"]=5200;self.put("marcos-fita.json",self.marks);self.assertTrue(self.errors())
    def test_missing_milestone(self):
        (self.run/"marco-008.png").unlink();self.assertTrue(self.errors())

if __name__=="__main__":unittest.main()
