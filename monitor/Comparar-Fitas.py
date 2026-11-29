"""Qualify two gameplay replays with identical input tape and measurement setup."""
import argparse, copy, hashlib, json, math, runpy, sys
from pathlib import Path
import numpy as np
from PIL import Image

CORE = runpy.run_path(str(Path(__file__).with_name("Comparar-Controle.py")))

def read(p):
    return json.loads(p.read_text(encoding="utf-8-sig"))

def tape_metadata(p):
    s=read(p/"fita.json")
    r=read(p/"rodada.json")
    e=read(p/"configuracao-efetiva.json")
    active=(p/"input-tape-control"/"active").read_text().strip()
    errors=[]
    if (p/"input-tape-control"/"error").exists() or not (p/"input-tape-control"/"done").is_file():
        errors.append("tape error or incomplete")
    if s.get("mode")!="replay" or r.get("tapeMode")!="Replay" or e.get("tapeMode")!="Replay":
        errors.append("not replay")
    if not (s["sha256"]==r["tapeHash"]==e["tapeHash"]):
        errors.append("tape identity mismatch")
    actual=Path(r["tapePath"])
    if not actual.is_file() or CORE["digest"](actual)!=s["sha256"]:
        errors.append("tape unavailable or changed")
    else:
        lines=actual.read_text(encoding="utf-8").splitlines()
        if len(lines)<3 or lines[0]!="VIC-PADTAPE 1" or not lines[-1].startswith("end "):
            errors.append("invalid or incomplete tape")
        elif int(s.get("events",-1))!=len(lines)-2 or int(s.get("duration_ms",-1))!=int(lines[-1].split()[1]):
            errors.append("tape event count or duration mismatch")
        elif int(s.get("elapsed_ms",-1))<int(s["duration_ms"]) or int(s["elapsed_ms"])-int(s["duration_ms"])>100:
            errors.append("tape end timing mismatch")
    if int(s.get("collapsed",999))!=0 or int(s.get("max_late_ms",999))>40:
        errors.append("missed or late input events")
    if not active.startswith("epoch_ms=") or int(active.split("=")[1])!=CORE["epoch_ms"](read(p/"janela.json")["start"]):
        errors.append("active start mismatch")
    return s,e,errors

def shots(a,b):
    output={}
    for name in ("varanda-antes.png","varanda-depois.png"):
        with Image.open(a/name) as im: x=np.asarray(im.convert("L"),dtype=np.float32)
        with Image.open(b/name) as im: y=np.asarray(im.convert("L"),dtype=np.float32)
        if x.shape!=y.shape: raise ValueError("image dimensions differ")
        # Corresponding start/end, never compare start to end of a moving route.
        # Exclude bottom HUD and center actor. Four broad static-background tiles.
        h,w=x.shape
        tiles=[(.07,.08,.42,.42),(.57,.08,.93,.42),(.07,.42,.36,.74),(.64,.42,.93,.74)]
        data=[]
        for x0,y0,x1,y1 in tiles:
            xx=x[int(h*y0):int(h*y1),int(w*x0):int(w*x1)]
            yy=y[int(h*y0):int(h*y1),int(w*x0):int(w*x1)]
            g=np.diff(xx,axis=1)[::2,::2].ravel()
            z=np.diff(yy,axis=1)[::2,::2].ravel()
            g-=g.mean(); z-=z.mean()
            norm=np.linalg.norm(g)*np.linalg.norm(z)
            corr=float(np.dot(g,z)/norm) if norm else 0.
            luma=float(abs(xx.mean()-yy.mean()))
            data.append({"gradientCorrelation":round(corr,4),"lumaDelta":round(luma,2),"pass":corr>=.75 and luma<=10})
        output[name]={"tiles":data,"pass":sum(t["pass"] for t in data)>=3}
    return output

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("left",type=Path)
    p.add_argument("right",type=Path)
    p.add_argument("--seconds",type=int,required=True)
    p.add_argument("--scene-verified",action="store_true",help="Only after visual inspection of corresponding captures")
    a=p.parse_args()
    if not 8<=a.seconds<=178:p.error("seconds must be 8..178")
    paths=[a.left,a.right]
    tapes=[tape_metadata(x) for x in paths]
    splits=[("start",0,a.seconds//2),("end",a.seconds//2,a.seconds-a.seconds//2),("full",0,a.seconds)]
    runs=[CORE["load_run"](x,splits,False,a.seconds) for x in paths]
    errors=[f"run {i+1}: {e}" for i,t in enumerate(tapes) for e in t[2]]
    if any(t[0]["sha256"]!=tapes[0][0]["sha256"] or t[0]["events"]!=tapes[0][0]["events"] or t[0]["duration_ms"]!=tapes[0][0]["duration_ms"] for t in tapes):
        errors.append("tapes differ")
    if tapes[0][1]["effectiveOptions"]!=tapes[1][1]["effectiveOptions"]:
        errors.append("effective options differ")
    offset=abs(runs[0]["identity"]["settleMs"]-runs[1]["identity"]["settleMs"])
    if offset>250:errors.append("settle mismatch >250 ms")
    right=copy.deepcopy(runs[1]);right["identity"]["settleMs"]=runs[0]["identity"]["settleMs"]
    image_check=shots(*paths)
    visual=all(v["pass"] for v in image_check.values())
    result=CORE["compare"](runs[0],right,.05,visual and a.scene_verified)
    result["runs"][1]=runs[1]
    result["errors"].extend(errors)
    result["qualified"]=result["qualified"] and not errors
    result["imageCheck"]=image_check
    result["humanVisualVerified"]=a.scene_verified
    result["tapeSummaries"]=[t[0] for t in tapes]
    result["settleDriftMs"]=offset
    print(json.dumps(result,indent=2,ensure_ascii=True))
    return 0 if result["qualified"] else 1
if __name__=="__main__":
    sys.exit(main())
