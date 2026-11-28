#!/usr/bin/env python3
"""Deterministic before/after benchmark for Resources/mlx_worker.py on SEA + ZH + KR LoL chat lines."""
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORKER = ROOT / "Resources" / "mlx_worker.py"
DEFAULT_PYTHON = Path.home() / "Library/Application Support/InGameTranslate/mlx-venv/bin/python"
MODEL_ID = sys.argv[1] if len(sys.argv) > 1 else "mlx-community/HY-MT1.5-1.8B-4bit"

CASES = [
    {
        "from_name": "Chinese (Simplified)",
        "from_code": "zh-Hans",
        "text": "打野来中路抓一下，对面没闪现",
        "terms": [
            {"source": "打野", "target": "jungler"},
            {"source": "中路", "target": "mid"},
            {"source": "抓一下", "target": "gank"},
            {"source": "没闪现", "target": "no flash"},
        ],
        "context": ["Enemy mid used flash"],
    },
    {
        "from_name": "Chinese (Simplified)",
        "from_code": "zh-Hans",
        "text": "别送了 稳住发育等打团",
        "terms": [
            {"source": "别送", "target": "stop feeding"},
            {"source": "发育", "target": "farm"},
            {"source": "打团", "target": "teamfight"},
        ],
        "context": [],
    },
    {
        "from_name": "Chinese (Traditional)",
        "from_code": "zh-Hant",
        "text": "對面打野在上路，趕緊拿大龍",
        "terms": [
            {"source": "打野", "target": "jungler"},
            {"source": "上路", "target": "top"},
            {"source": "大龍", "target": "baron"},
        ],
        "context": [],
    },
    {
        "from_name": "Korean",
        "from_code": "ko",
        "text": "미드 갱 좀 와주세요 플래시 없어요",
        "pre_text": "미드 gank 좀 와주세요 flash 없어요",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Korean",
        "from_code": "ko",
        "text": "정글 차이 개심하네 서렌 치자",
        "pre_text": "jungle diff 개심하네 surrender 치자",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Vietnamese",
        "from_code": "vi",
        "text": "giúp mình ăn rồng với anh em",
        "pre_text": "giúp mình take dragon với anh em",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Vietnamese",
        "from_code": "vi",
        "text": "rừng ngu vkl không xuống gank bot",
        "pre_text": "jungler stupid as fuck không xuống gank bot",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Thai",
        "from_code": "th",
        "text": "ป่ามาช่วยกลางหน่อย ไม่มีแฟลช",
        "pre_text": "jungler มาช่วย mid หน่อย no flash",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Thai",
        "from_code": "th",
        "text": "อย่าแจกเยอะ เล่นเซฟหน่อย",
        "pre_text": "อย่า feed เยอะ เล่น safe หน่อย",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Tagalog / Filipino",
        "from_code": "tl",
        "text": "tulong sa mid lods walang flash kalaban",
        "pre_text": "tulong sa mid bro no flash kalaban",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Tagalog / Filipino",
        "from_code": "tl",
        "text": "mga potangina mid bawi tayo",
        "pre_text": "fuckers mid we can still come back",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Malay",
        "from_code": "ms",
        "text": "jom ambik baron sekarang diorang mati",
        "pre_text": "jom ambik baron sekarang diorang mati",
        "terms": [],
        "context": [],
    },
    {
        "from_name": "Indonesian",
        "from_code": "id",
        "text": "bantu bot dong jangan farm terus",
        "pre_text": "bantu bot dong jangan farm terus",
        "terms": [],
        "context": [],
    },
]


def main():
    py = str(DEFAULT_PYTHON) if DEFAULT_PYTHON.exists() else sys.executable
    proc = subprocess.Popen(
        [py, "-u", str(WORKER)],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )

    def send(payload):
        proc.stdin.write(json.dumps(payload, ensure_ascii=False) + "\n")
        proc.stdin.flush()
        return json.loads(proc.stdout.readline())

    status = send({"op": "status", "model": MODEL_ID})
    print(f"Model: {MODEL_ID} | status={status}")

    latencies = []
    for case in CASES:
        req = {"op": "translate", "model": MODEL_ID, **case}
        t0 = time.perf_counter()
        resp = send(req)
        ms = (time.perf_counter() - t0) * 1000.0
        latencies.append(ms)
        out = resp.get("translation", f"ERROR: {resp.get('error')}")
        print(f"[{case['from_code']:7s}] {ms:6.0f}ms | {case['text']} -> {out}")

    warm = sorted(latencies[1:])
    median = warm[len(warm) // 2] if warm else latencies[0]
    print(f"\nCold first call: {latencies[0]:.0f}ms | Warm median ({len(warm)} lines): {median:.0f}ms")
    send({"op": "quit"})
    proc.wait(timeout=5)


if __name__ == "__main__":
    main()
