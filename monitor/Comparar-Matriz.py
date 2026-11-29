"""Strict qualification for the new benchmark schema, preserving the original comparator."""
import argparse
import copy
import json
import runpy
from pathlib import Path

CORE = runpy.run_path(str(Path(__file__).with_name("Comparar-Controle.py")))
REQUIRED = {"VICTORY_MAP_THREADS", "VICTORY_MAP_SAME", "VICTORY_MAP_RUNS",
            "VICTORY_WAVE_PAIRED_FOR", "VICTORY_THIN", "VICTORY_WIDE_WAKE"}
OPTION = {"same": "VICTORY_MAP_SAME", "runs": "VICTORY_MAP_RUNS",
          "threads": "VICTORY_MAP_THREADS", "wave": "VICTORY_WAVE_PAIRED_FOR"}
IDENTITY = {"same": set(), "runs": set(), "threads": {"mapThreads"},
            "wave": {"wave", "cache"}, "parity": {"binaryHash", "cache"}, "aa": set()}
WATER = "5dc3b25986622949"
LIGHT = WATER + ",6f225b641c5b0708"

def differences(a, b):
    return {key for key in a.keys() | b.keys() if a.get(key) != b.get(key)}

def snapshot(path):
    recorded = CORE["record"](path, "rodada.json")
    effective = CORE["record"](path, "configuracao-efetiva.json")
    opts = effective.get("effectiveOptions", {})
    if effective.get("schema") != 2 or not REQUIRED <= opts.keys():
        raise ValueError(f"{path}: schema 2/full options required")
    for name, env in (("mapThreads", "VICTORY_MAP_THREADS"), ("mapSame", "VICTORY_MAP_SAME"),
                      ("mapRuns", "VICTORY_MAP_RUNS"), ("wavePairedFor", "VICTORY_WAVE_PAIRED_FOR")):
        if str(recorded.get(name)) != str(opts[env]):
            raise ValueError(f"{path}: requested/effective mismatch {name}")
        if name != "wavePairedFor" and str(effective.get(name)) != str(opts[env]):
            raise ValueError(f"{path}: inconsistent snapshot {name}")
    if opts["VICTORY_MAP_SAME"] == "1" and opts["VICTORY_MAP_THREADS"] == "1" and opts["VICTORY_MAP_RUNS"] == "0":
        raise ValueError(f"{path}: SAME inactive with one thread and RUNS off")
    if opts["VICTORY_WAVE_PAIRED_FOR"] != effective.get("wave"):
        raise ValueError(f"{path}: inconsistent wave snapshot")
    return effective

def validate_delta(a, b, left_id, right_id, mode):
    errors=[]
    actual=differences(a["effectiveOptions"], b["effectiveOptions"])
    expected={OPTION[mode]} if mode in OPTION else set()
    if actual != expected:
        errors.append(f"unexpected effective options delta: {sorted(actual)} vs {sorted(expected)}")
    fields=differences(left_id,right_id)
    if fields != IDENTITY[mode]:
        errors.append(f"unexpected identity delta: {sorted(fields)} vs {sorted(IDENTITY[mode])}")
    if mode == "wave" and {a["wave"], b["wave"]} != {WATER, LIGHT}:
        errors.append("wave comparison must be water vs water+LocalLights")
    if mode == "parity" and any(x["effectiveOptions"][k] != "0" for x in (a,b) for k in ("VICTORY_MAP_SAME","VICTORY_MAP_RUNS")):
        errors.append("parity requires both experimental flags off")
    return errors

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("reference",type=Path)
    p.add_argument("candidate",type=Path)
    p.add_argument("--mode",choices=tuple(IDENTITY),required=True)
    p.add_argument("--seconds",type=int,default=16)
    p.add_argument("--scene-verified",action="store_true")
    args=p.parse_args()
    if not 5 <= args.seconds <= 180: p.error("seconds must be 5..180")
    try:
        paths=[args.reference,args.candidate]
        a,b=[snapshot(x) for x in paths]
        left,right=[CORE["load_run"](x,[("parado",0,args.seconds)],False,args.seconds) for x in paths]
        errors=validate_delta(a,b,left["identity"],right["identity"],args.mode)
        normalized=copy.deepcopy(right)
        for k in IDENTITY[args.mode]: normalized["identity"][k]=left["identity"][k]
        result=CORE["compare"](left,normalized,.05,args.scene_verified)
        result["runs"][1]=right
        result["effectiveOptions"]=[a["effectiveOptions"],b["effectiveOptions"]]
        result["mode"]=args.mode
        result["errors"].extend(errors)
        result["qualified"]=result["qualified"] and not errors
        print(json.dumps(result,ensure_ascii=True,indent=2))
        return 0 if result["qualified"] else 1
    except (ValueError,OSError,KeyError,TypeError) as e:
        p.exit(2,f"Invalid experiment: {e}\n")
if __name__=="__main__":
    raise SystemExit(main())
