"""Rank locally collected changes; never modifies technical-review cursor."""
import argparse
import json
import re
from pathlib import Path

TOPICS = (
    (100, "benchmark/input", r"(?:input|gamepad|pad readings|controller|keyboard).{0,80}(?:record|replay|tape)|(?:record|replay).{0,60}(?:input|gamepad|pad readings|controller)|padtape|checkpoint|benchmark"),
    (95, "mapping/tail", r"copy.?page.?mapping|xmem|map[_ -]?(?:same|runs|alias|threads)|map.?physical.?pages|remap|backing runs|mapping.*lock"),
    (90, "LocalLights/GPU", r"local.?lights|6f225b641c5b0708|5dc3b25986622949|02384a60fda6f2d0|compute.?relocations"),
    (80, "submission/relay", r"land_card|card[_ -]?(?:steps|compare|rehash)|relay|submit|write.?watch|dirty.?pages|journal|readback"),
    (75, "integrity/VRAM", r"descriptor|dropped draws|(?:vram|memory).{0,40}(?:budget|pressure|residen|8\s*(?:gb|gib))|(?:8\s*(?:gb|gib)).{0,40}(?:memory|vram)|eviction|texture.{0,20}(?:upload|stream|backing)"),
    (60, "shaders/cache", r"wave.?64|shader.{0,20}(?:cache|compiler|translation|pipeline)|pipeline.{0,20}(?:cache|warm)|pso|shader.{0,30}(?:invalid|refus)"),
    (45, "frame pacing", r"frametime|frame time|p95|p99|present|fence|latency|gpu idle|stall"),
)
PATTERNS = [(score, topic, re.compile(pattern, re.I)) for score, topic, pattern in TOPICS]

def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))

def classify(title):
    matches = [(score, topic) for score, topic, pattern in PATTERNS if pattern.search(title)]
    if not matches:
        return 0, []
    return max(s for s, _ in matches) + min(10, 2*(len(matches)-1)), [t for _,t in matches]

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("data_dir",type=Path);p.add_argument("--limit",type=int,default=40);p.add_argument("--output",type=Path)
    a=p.parse_args();d=a.data_dir
    cursor=load(d/"triagem.json")
    reviewed=set(cursor.get("reviewedIds",[]))
    revisions=set(cursor.get("revisoesTecnicas",[]))
    versions={}
    for x in cursor.get("itensTecnicos",[]):
        versions[x["url"]]=max(versions.get(x["url"],""),x["updated"])
    entries=[]
    for f in (d/"mudancas").glob("*.json"):
        e=load(f)
        if e.get("id") in reviewed:continue
        repo=e.get("repo","")
        commits=[c for c in e.get("commits",[]) if isinstance(c,dict) and f"{repo}@{c.get('sha')}" not in revisions]
        raw=" ".join([str(e.get("ref","")),*(str(c.get("subject","")) for c in commits),*(str(x) for x in e.get("files",[]) or [])])
        score,topics=classify(raw)
        if score:
            entries.append({"kind":"ref","repo":repo,"id":e["id"],"sha":e.get("current"),"ref":e.get("ref"),"updated":e.get("observedAt"),"score":score,"topics":topics,"commits":commits,"source":e.get("source"),"needs_diff_review":True})
    for f in (d/"issues").glob("*.json"):
        feed=load(f)
        for item in feed.get("items",{}).values():
            if not item.get("url") or item.get("updated","")<=versions.get(item["url"],""):continue
            score,topics=classify(item.get("title",""))
            if score:entries.append({"kind":item.get("kind","issue"),"repo":feed.get("repo"),"url":item["url"],"title":item.get("title"),"updated":item.get("updated"),"score":score,"topics":topics,"needs_diff_review":True})
    entries.sort(key=lambda x:(x["score"],x.get("updated") or ""),reverse=True)
    # Multiple refs can point to the same change. Collapse only the presentation, never the cursor.
    grouped={}
    for x in entries:
        k=(x["repo"],x.get("sha") or x.get("url"))
        if k not in grouped:
            grouped[k]=x
            x["additional_event_ids"]=[]
        elif x.get("id"):
            grouped[k]["additional_event_ids"].append(x["id"])
    result={"notice":"Keyword ranking only; no automatic code review or cursor advance.",
            "lastTechnicalReview":cursor.get("lastReviewedAt"),"matches":len(entries),
            "uniqueMatches":len(grouped),"entries":list(grouped.values())[:a.limit]}
    out=json.dumps(result,ensure_ascii=True,indent=2)
    if a.output:a.output.write_text(out+"\n",encoding="utf-8")
    print(f"{len(entries)} matching events/items, {len(grouped)} unique candidates; output: {a.output}")
if __name__=="__main__":main()
