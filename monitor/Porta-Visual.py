"""Fail-closed visual gate for a local, manually verified exploration anchor.

Use only a crop of the game's client area. A match is evidence of pose/camera
similarity, not proof of controllability or deterministic simulation.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image

MIN_CORRELATION = .80
MAX_LUMA_DELTA = 10.0
MIN_GRADIENT_STD = 2.0
MIN_SIZE = 32

def digest(path):
    with Path(path).open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def load_image(path):
    with Image.open(path) as im:
        return np.asarray(im.convert("L"), dtype=np.float32)

def crop(im, box):
    h,w=im.shape
    if len(box)!=4 or any(type(x) is not int for x in box):
        raise ValueError("ROI must be four integer pixel coordinates")
    x0,y0,x1,y1=box
    if not (0<=x0<x1<=w and 0<=y0<y1<=h and min(x1-x0,y1-y0)>=MIN_SIZE):
        raise ValueError("ROI outside image or too small")
    return im[y0:y1,x0:x1]

def compare_roi(reference, observed):
    # Use signed gradients in both axes, with a luminance constraint.
    # Avoid broad featureless regions which can accidentally pass.
    def features(a):
        x=np.diff(a,axis=1)[::2,::2].ravel()
        y=np.diff(a,axis=0)[::2,::2].ravel()
        return np.concatenate((x,y))
    a,b=features(reference),features(observed)
    sa,sb=float(a.std()),float(b.std())
    aa,bb=a-a.mean(),b-b.mean()
    denom=float(np.linalg.norm(aa)*np.linalg.norm(bb))
    corr=float(np.dot(aa,bb)/denom) if denom else 0.0
    luma=float(abs(reference.mean()-observed.mean()))
    ok=min(sa,sb)>=MIN_GRADIENT_STD and corr>=MIN_CORRELATION and luma<=MAX_LUMA_DELTA
    return {"correlation":round(corr,4),"lumaDelta":round(luma,3),
            "gradientStd":[round(sa,3),round(sb,3)],"pass":bool(ok)}

def load_anchor(manifest):
    manifest=Path(manifest)
    data=json.loads(manifest.read_text(encoding="utf-8-sig"))
    if data.get("schema")!=1 or data.get("purpose")!="exploration":
        raise ValueError("expected schema 1 exploration anchor")
    if data.get("humanVerifiedControl") is not True or not isinstance(data.get("controlEvidence"),str) or not data["controlEvidence"].strip():
        raise ValueError("human verification of actual control is required")
    # Require a sibling file, not an absolute path or traversal.
    name=data.get("image")
    if not isinstance(name,str) or Path(name).name!=name or not name.lower().endswith(".png"):
        raise ValueError("anchor image must be a sibling PNG")
    image=manifest.parent/name
    if digest(image)!=data.get("imageSha256"):
        raise ValueError("anchor image hash mismatch")
    ref=load_image(image)
    if data.get("size")!=[ref.shape[1],ref.shape[0]]:
        raise ValueError("anchor size mismatch")
    rois=data.get("rois",[])
    if not isinstance(rois,list) or len(rois)<3 or len(rois)>8:
        raise ValueError("three to eight fixed ROIs required")
    names=set()
    for r in rois:
        name=r.get("name")
        if not isinstance(name,str) or not name or name in names: raise ValueError("duplicate/missing ROI name")
        names.add(name)
        if r.get("kind") not in ("geometry","pose"): raise ValueError("bad ROI kind")
        if not compare_roi(crop(ref,r["box"]),crop(ref,r["box"]))["pass"]:
            raise ValueError(f"featureless anchor ROI: {name}")
    if sum(r["kind"]=="geometry" for r in rois)<2 or sum(r["kind"]=="pose" for r in rois)<1:
        raise ValueError("need two geometry ROIs and one pose ROI")
    return data,ref,image

def evaluate(manifest, candidate):
    data,ref,image=load_anchor(manifest)
    other=load_image(candidate)
    if ref.shape!=other.shape: raise ValueError("candidate size mismatch")
    results=[]
    for r in data["rois"]:
        result=compare_roi(crop(ref,r["box"]),crop(other,r["box"]))
        results.append({"name":r["name"],"kind":r["kind"],**result})
    return {"schema":1,"anchorManifestSha256":digest(manifest),"anchorImageSha256":digest(image),
            "candidateSha256":digest(candidate),"rois":results,"pass":all(r["pass"] for r in results)}

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest",type=Path)
    p.add_argument("candidate",type=Path,nargs="?")
    a=p.parse_args()
    try:
        if a.candidate is None:
            data,_,image=load_anchor(a.manifest)
            report={"schema":1,"anchorManifestSha256":digest(a.manifest),"anchorImageSha256":digest(image),
                    "size":data["size"],"pass":True}
        else: report=evaluate(a.manifest,a.candidate)
        print(json.dumps(report,ensure_ascii=True))
        return 0 if report["pass"] else 1
    except (OSError,ValueError,KeyError,TypeError) as exc:
        print(json.dumps({"schema":1,"pass":False,"error":str(exc)},ensure_ascii=True))
        return 2

if __name__=="__main__":sys.exit(main())
