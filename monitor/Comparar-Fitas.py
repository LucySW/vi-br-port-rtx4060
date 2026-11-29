"""Qualify two gameplay replays with identical input tape and measurement setup."""
import argparse, copy, hashlib, json, math, runpy, sys
from pathlib import Path
import numpy as np
from PIL import Image

CORE = runpy.run_path(str(Path(__file__).with_name("Comparar-Controle.py")))
GATE = runpy.run_path(str(Path(__file__).with_name("Porta-Visual.py")))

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

def shots(a,b,names=("varanda-antes.png","varanda-depois.png")):
    output={}
    for name in names:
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

def gate_metadata(p, seconds):
    errors=[]
    try:
        gate=read(p/"porta-visual.json")
        window=read(p/"janela.json")
        samples=gate["samples"]
        manifest=Path(gate["manifestPath"])
        expected=gate["anchorManifestSha256"]
        if not gate.get("passed") or CORE["digest"](manifest)!=expected or window["gateManifestSha256"]!=expected:
            errors.append("visual gate identity mismatch")
        if len(samples)<2 or not all(v.get("accepted") for v in samples[-2:]):
            errors.append("visual gate requires consecutive accepted samples")
        else:
            last=samples[-1]
            for sample in samples[-2:]:
                name=sample["file"]
                if Path(name).name!=name: raise ValueError("invalid gate sample name")
                actual=GATE["evaluate"](manifest,p/"visual-gate"/name)
                if actual!=sample["report"] or not actual["pass"]:
                    errors.append("gate evidence differs from recomputation")
            t0,t1=[CORE["epoch_ms"](v["capturedAt"]) for v in samples[-2:]]
            active=CORE["epoch_ms"](window["start"])
            if not (0<t1-t0<=2500 and 0<=active-t1<=1500):
                errors.append("visual gate timing mismatch")
            if gate["approvedFile"]!=last["file"] or CORE["digest"](p/"varanda-antes.png")!=last["report"]["candidateSha256"]:
                errors.append("approved screenshot mismatch")
        marks=read(p/"marcos-fita.json")
        offsets=[seconds//3,seconds*2//3]
        if [m["targetSeconds"] for m in marks]!=offsets:
            errors.append("missing/wrong route milestones")
        else:
            for m,offset in zip(marks,offsets):
                name=f"marco-{offset:03d}.png"
                if m["file"]!=name or not (offset*1000<=m["beforeMs"]<=m["afterMs"]<=offset*1000+1000) or not (p/name).is_file():
                    errors.append("missing or late milestone")
        return expected, errors
    except (OSError,ValueError,KeyError,TypeError,IndexError) as e:
        return None,[f"invalid or missing gate/milestones: {e}"]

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
    gates=[gate_metadata(x,a.seconds) for x in paths]
    errors.extend(f"run {i+1}: {e}" for i,g in enumerate(gates) for e in g[1])
    if not gates[0][0] or gates[0][0]!=gates[1][0]:errors.append("anchor mismatch")
    names=("varanda-antes.png",f"marco-{a.seconds//3:03d}.png",f"marco-{a.seconds*2//3:03d}.png","varanda-depois.png")
    image_check={}
    for name in names:
        if all((p/name).is_file() for p in paths):
            image_check.update(shots(*paths,names=(name,)))
        else:image_check[name]={"pass":False,"error":"missing corresponding capture"}
    visual=all(v["pass"] for v in image_check.values())
    result=CORE["compare"](runs[0],right,.05,visual and a.scene_verified)
    result["runs"][1]=runs[1]
    result["errors"].extend(errors)
    result["qualified"]=result["qualified"] and not errors
    result["imageCheck"]=image_check
    result["humanVisualVerified"]=a.scene_verified
    result["tapeSummaries"]=[t[0] for t in tapes]
    result["gateAnchorHashes"]=[g[0] for g in gates]
    result["settleDriftMs"]=offset
    print(json.dumps(result,indent=2,ensure_ascii=True))
    return 0 if result["qualified"] else 1
if __name__=="__main__":
    sys.exit(main())
