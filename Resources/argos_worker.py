#!/usr/bin/env python3
"""Lightweight persistent JSON-lines worker running installed Argos Translate models directly via CTranslate2 + SentencePiece."""
import json
import os
import re
import sys
from pathlib import Path

try:
    import ctranslate2
    import sentencepiece as spm
except Exception as exc:
    sys.stdout.write(json.dumps({"ok": False, "error": f"Missing ctranslate2/sentencepiece: {exc}"}) + "\n")
    sys.stdout.flush()
    sys.exit(1)

PACKAGES_DIR = Path(os.environ.get("ARGOS_PACKAGES_DIR", Path.home() / ".local/share/argos-translate/packages"))
LOADED_ENGINES = {}


def discover_packages():
    """Returns dict mapping source_code -> package Path for all installed <src> -> en Argos packages."""
    found = {}
    if not PACKAGES_DIR.exists():
        return found
    for entry in sorted(PACKAGES_DIR.iterdir()):
        meta_path = entry / "metadata.json"
        model_dir = entry / "model"
        spm_path = entry / "sentencepiece.model"
        if not (meta_path.is_file() and model_dir.is_dir() and spm_path.is_file()):
            continue
        try:
            meta = json.loads(meta_path.read_text(encoding="utf-8"))
            if meta.get("to_code") == "en" and meta.get("from_code"):
                found[meta["from_code"]] = entry
        except Exception:
            continue
    return found


def get_engine(src_code):
    if src_code in LOADED_ENGINES:
        return LOADED_ENGINES[src_code]
    pkgs = discover_packages()
    pkg_dir = pkgs.get(src_code)
    if not pkg_dir:
        raise RuntimeError(f"Argos package {src_code}->en is not installed")
    translator = ctranslate2.Translator(str(pkg_dir / "model"), device="cpu", inter_threads=1, intra_threads=2)
    sp = spm.SentencePieceProcessor(model_file=str(pkg_dir / "sentencepiece.model"))
    LOADED_ENGINES[src_code] = (translator, sp)
    return translator, sp


def decode_tokens(sp, tokens):
    text = sp.decode(tokens)
    text = text.replace("\u2581", " ")
    text = re.sub(r"\s+", " ", text).strip()
    text = re.sub(r"\s+([.,!?;:])", r"\1", text)
    return text


def translate_text(src_code, text):
    translator, sp = get_engine(src_code)
    tokens = sp.encode(text, out_type=str)
    if not tokens:
        return text
    results = translator.translate_batch([tokens], beam_size=2, max_decoding_length=128)
    hyp = results[0].hypotheses[0] if results and results[0].hypotheses else []
    return decode_tokens(sp, hyp) if hyp else text


def main():
    while True:
        raw_line = sys.stdin.readline()
        if not raw_line:
            break
        line = raw_line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
            op = req.get("op")
            if op == "status":
                installed = sorted(discover_packages().keys())
                resp = {"ok": True, "installed": installed}
            elif op == "translate":
                src = req.get("from", "")
                text = req.get("text", "")
                if not src or not text:
                    resp = {"ok": False, "error": "Missing source language or text"}
                else:
                    translated = translate_text(src, text)
                    resp = {"ok": True, "translation": translated}
            elif op == "quit":
                sys.stdout.write(json.dumps({"ok": True}) + "\n")
                sys.stdout.flush()
                break
            else:
                resp = {"ok": False, "error": f"Unknown op: {op}"}
        except Exception as exc:
            resp = {"ok": False, "error": str(exc)}

        sys.stdout.write(json.dumps(resp, ensure_ascii=False) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
