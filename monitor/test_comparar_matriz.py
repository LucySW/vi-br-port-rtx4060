import copy
import runpy
import unittest
from pathlib import Path
M=runpy.run_path(str(Path(__file__).with_name("Comparar-Matriz.py")))
def effective():
    return {"wave":M["WATER"],"effectiveOptions":{"VICTORY_MAP_THREADS":"1","VICTORY_MAP_SAME":"0","VICTORY_MAP_RUNS":"0","VICTORY_WAVE_PAIRED_FOR":M["WATER"],"VICTORY_THIN":"1","VICTORY_WIDE_WAKE":"1"}}
def identity():
    return {"binaryHash":"A","launcherHash":"L","cache":"same","mapThreads":1,"wave":M["WATER"],"settleMs":21000}
class MatrixTests(unittest.TestCase):
    def check(self,a,b,ia,ib,mode):return M["validate_delta"](a,b,ia,ib,mode)
    def test_runs_only(self):
        a=effective();b=copy.deepcopy(a);b["effectiveOptions"]["VICTORY_MAP_RUNS"]="1";i=identity()
        self.assertEqual(self.check(a,b,i,i,"runs"),[])
    def test_widewake_contamination(self):
        a=effective();b=copy.deepcopy(a);b["effectiveOptions"].update(VICTORY_MAP_RUNS="1",VICTORY_WIDE_WAKE="0");i=identity()
        self.assertTrue(self.check(a,b,i,i,"runs"))
    def test_threads_mismatch(self):
        a=effective();b=copy.deepcopy(a);b["effectiveOptions"]["VICTORY_MAP_THREADS"]="8";i=identity()
        self.assertTrue(self.check(a,b,i,i,"threads"))
    def test_parity(self):
        a=effective();i=identity();j=dict(i,binaryHash="B",cache="separate")
        self.assertEqual(self.check(a,a,i,j,"parity"),[])
        b=copy.deepcopy(a);b["effectiveOptions"]["VICTORY_MAP_RUNS"]="1"
        self.assertTrue(self.check(a,b,i,j,"parity"))
    def test_wave_cache(self):
        a=effective();b=copy.deepcopy(a);b["wave"]=M["LIGHT"];b["effectiveOptions"]["VICTORY_WAVE_PAIRED_FOR"]=M["LIGHT"]
        i=identity();j=dict(i,wave=M["LIGHT"],cache="other")
        self.assertEqual(self.check(a,b,i,j,"wave"),[])
        self.assertTrue(self.check(a,b,i,dict(j,cache=i["cache"]),"wave"))
    def test_noop(self):
        a=effective();i=identity();self.assertTrue(self.check(a,a,i,i,"same"))
if __name__=="__main__":unittest.main()
