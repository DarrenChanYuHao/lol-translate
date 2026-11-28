#!/usr/bin/env python3
"""Train, evaluate, and export the local Type 1 Latin language decision model.

Architecture:
  - 5-class multinomial Logistic Regression over hashed subword + word features:
      classes: 0=en, 1=tl, 2=id, 3=ms, 4=vi (ASCII / diacritic-stripped Vietnamese)
  - Exact deterministic FNV-1a 32-bit + avalanche finalizer hashing into power-of-2 buckets
    with signed hashing (+1/-1) and L2 normalization (bit-identical to Swift runtime).
  - Features:
      * word-bounded char 2..5 grams (weight 1.0)
      * word unigrams (weight 1.5)
      * word bigrams (weight 1.2)
  - Quantized Int8 bucket-major binary format ("LID1") bundled into InGameTranslateCore.
"""

from __future__ import annotations

import argparse
import bz2
import math
import os
import random
import re
import struct
import sys
import time
import unicodedata
from collections import Counter
from pathlib import Path

import numpy as np
from scipy.sparse import csr_matrix
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import classification_report, confusion_matrix, f1_score

CLASSES = ["en", "tl", "id", "ms", "vi"]
CLASS_TO_IDX = {c: i for i, c in enumerate(CLASSES)}

# Bit-exact constants shared with Sources/InGameTranslateCore/Translation/LatinLanguageClassifier.swift
MAGIC = b"LID1"
FORMAT_VERSION = 1
MIN_NGRAM = 2
MAX_NGRAM = 5
WORD_WEIGHT = 1.5
BIGRAM_WEIGHT = 1.2


def strip_diacritics_ascii(text: str) -> str:
    # Handle Vietnamese đ/Đ explicitly before NFD decomposition.
    text = text.replace("đ", "d").replace("Đ", "d")
    decomposed = unicodedata.normalize("NFD", text.lower())
    out = []
    for ch in decomposed:
        if unicodedata.category(ch) == "Mn":
            continue
        if ch in ("'", "’", "`"):
            continue
        if ("a" <= ch <= "z") or ("0" <= ch <= "9"):
            out.append(ch)
        else:
            out.append(" ")
    return "".join(out)


def extract_tokens(text: str) -> list[str]:
    cleaned = strip_diacritics_ascii(text)
    tokens = []
    for tok in cleaned.split():
        # Skip pure numeric tokens (timestamps, gold counts, damage numbers)
        if tok.isdigit():
            continue
        tokens.append(tok)
    return tokens


def fnv1a_32_mixed(data: bytes) -> int:
    h = 0x811C9DC5
    for b in data:
        h ^= b
        h = (h * 0x01000193) & 0xFFFFFFFF
    # Murmur3 fmix32 avalanche so low bucket bits and top sign bit are well-mixed.
    h ^= h >> 16
    h = (h * 0x85EBCA6B) & 0xFFFFFFFF
    h ^= h >> 13
    h = (h * 0xC2B2AE35) & 0xFFFFFFFF
    h ^= h >> 16
    return h


def hash_text_features(text: str, num_buckets: int) -> dict[int, float]:
    tokens = extract_tokens(text)
    if not tokens:
        return {}

    mask = num_buckets - 1
    acc: dict[int, float] = {}

    def add_feat(feat_bytes: bytes, weight: float) -> None:
        h = fnv1a_32_mixed(feat_bytes)
        bucket = h & mask
        sign = 1.0 if ((h >> 31) == 0) else -1.0
        acc[bucket] = acc.get(bucket, 0.0) + sign * weight

    for tok in tokens:
        t_bytes = tok.encode("ascii")
        # Word unigram
        add_feat(b"w:" + t_bytes, WORD_WEIGHT)
        # Word-bounded char 2..5 grams
        padded = b" " + t_bytes + b" "
        plen = len(padded)
        for n in range(MIN_NGRAM, MAX_NGRAM + 1):
            if plen < n:
                break
            for i in range(plen - n + 1):
                add_feat(b"c:" + padded[i : i + n], 1.0)

    # Word bigrams
    for i in range(len(tokens) - 1):
        bg = b"b:" + tokens[i].encode("ascii") + b" " + tokens[i + 1].encode("ascii")
        add_feat(bg, BIGRAM_WEIGHT)

    # L2 normalize
    norm_sq = sum(v * v for v in acc.values())
    if norm_sq <= 0.0:
        return {}
    inv_norm = 1.0 / math.sqrt(norm_sq)
    return {k: v * inv_norm for k, v in acc.items() if abs(v) > 1e-12}


def build_csr_matrix(texts: list[str], num_buckets: int) -> csr_matrix:
    indptr = [0]
    indices: list[int] = []
    data: list[float] = []
    for text in texts:
        feats = hash_text_features(text, num_buckets)
        for k, v in feats.items():
            indices.append(k)
            data.append(v)
        indptr.append(len(indices))
    return csr_matrix(
        (np.array(data, dtype=np.float32), np.array(indices, dtype=np.int32), np.array(indptr, dtype=np.int32)),
        shape=(len(texts), num_buckets),
        dtype=np.float32,
    )


def load_tatoeba(path: Path, max_lines: int | None, rng: random.Random, ascii_fold: bool = False) -> list[str]:
    lines: list[str] = []
    with bz2.open(path, "rt", encoding="utf-8", errors="ignore") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t", 2)
            if len(parts) < 3:
                continue
            text = parts[2].strip()
            if not text:
                continue
            if ascii_fold:
                text = strip_diacritics_ascii(text)
                text = " ".join(text.split())
            toks = extract_tokens(text)
            if len(toks) < 2 or len(toks) > 20:
                continue
            lines.append(text)
    rng.shuffle(lines)
    if max_lines is not None and len(lines) > max_lines:
        lines = lines[:max_lines]
    return lines


LOL_NEUTRAL_TERMS = [
    "mid", "top", "bot", "jg", "jungler", "supp", "support", "adc",
    "gank", "flash", "ult", "baron", "dragon", "drake", "herald",
    "tower", "turret", "wave", "minion", "push", "farm", "roam",
    "ward", "bush", "river", "lane", "clash", "teamfight", "diff",
    "gap", "feed", "carry", "reset", "recall", "dive", "kite",
    "smite", "ignite", "tp", "shield", "heal", "cd", "mana", "hp",
    "ahri", "zed", "yasuo", "lee sin", "lux", "jinx", "ekko",
    "tristana", "veigar", "pantheon", "akali", "jayce", "vi",
]

CODE_SWITCH_FILLERS = [
    "pls", "please", "now", "bro", "help", "mid", "top", "bot",
    "baron", "dragon", "gank", "flash", "ult", "ward", "push", "farm",
]

# Domain-register training phrases (strictly disjoint from scripts/eval_lol_chat.tsv).
DOMAIN_SEEDS: dict[str, list[str]] = {
    "en": [
        "gg", "glhf", "wp", "mb", "ty", "np", "omw", "brb", "afk", "ff", "ff15", "ff20",
        "no flash", "no ult", "no tp", "no summs", "care top", "care bot", "care mid",
        "mid missing", "top missing", "bot missing", "ss mid", "mia top",
        "jg diff", "top diff", "bot diff", "supp diff", "adc gap", "team diff",
        "im roaming", "i am roaming", "jst farm", "gon roam", "im gonna recall",
        "hes low", "shes one hp", "they are on baron", "theyre doing drake",
        "dont fight", "dont dive", "dont int", "dont chase", "dont feed",
        "play safe", "hug tower", "freeze wave", "shove wave", "crash wave",
        "need help", "come help", "help me", "follow me", "group mid",
        "take tower", "get drag", "do baron", "rush baron", "end game",
        "nice job", "good job", "well played", "my fault", "sorry lagging",
        "buy armor", "buy mr", "build pen", "need vision", "sweep bush",
        "he used flash", "she used ignite", "used exhaust", "used barrier",
        "he has teleport", "she is fed", "we outscale", "wait for lvl 6",
        "pre level 6", "after level 6", "mage is op", "tanks are unkillable",
        "u got this", "ur fine", "idk man", "idc anymore", "lets just play",
        "bro chill", "dude relax", "pls ward", "plz group", "thx bro",
        "why u running", "what r u doing", "where is jg", "who fed him",
        "stop flaming", "mute all", "focus adc", "peel for carry", "engage now",
        "im oom", "low hp", "need blue", "take red", "give leash",
        "he ate my cannon", "stop taking my cs", "let me stack", "go split top",
        "wait 10 sec for ult", "cd 20s", "back off", "run away", "get out",
        "ez clap", "close one", "unlucky", "worth it", "not worth",
        "i am just farming", "still too weak right now", "cant fight yet",
    ],
    "tl": [
        "hoy", "uy", "hoy tulong", "uy gank", "tulong", "tulong mid", "tulong bot", "tulong top",
        "moko", "diko", "dimo", "dina", "nako", "nalang", "sakin", "sayo",
        "nagward", "nagroam", "nagrecall", "nagfarm", "nagdive", "nagpush", "naggank",
        "magward", "magroam", "magrecall", "magfarm", "magdive", "magpush", "maggank",
        "pakiward", "pakitulong", "pakipush", "pakidive", "pakigank", "pakibantay",
        "wag ka magfeed", "bobo mo", "tanga ka", "gago ka", "ulol", "kupal",
        "yawa", "pisti", "piste", "giatay", "amaw", "bugo", "hayop", "bwisit",
        "putangina", "tangina", "pakyu", "ptngina", "potangina", "kingina",
        "lods tulong", "kuya gank", "beh atras", "tol sabay", "paps push",
        "wag muna", "tara clash", "atras na", "takbo na", "laban na", "bawi lang",
        "walang flash", "walang ult", "walang mana", "walang damage", "walang ward",
        "patay ka dyan", "pinatay ako", "papatayin kita", "namatay na naman",
        "naglalaro ka ba", "nagtatago sila", "nagrerecall na", "nagward ako",
        "magfarm ka muna", "magbantay ka", "magrecall na", "maggroup tayo",
        "pakitulong dito", "pakiward baron", "pakisama sa clash",
        "pinapabayaan mo ko", "pinapalo ako", "pinaglalaruan tayo",
        "nakakawalang gana", "nakakabadtrip", "nakakatawa",
        "diko alam", "dimo nakita", "dina kaya", "wala na talo na",
        "sakin blue", "sayo red", "kailangan natin tank", "pwede na baron",
        "sobrang sakit", "ang hina ko pa", "ang kunat nila", "baog na baog",
        "bano naman", "bulok kampi", "benta ka ba", "pitasin natin",
        "iwan mo na yan", "habulin natin", "agawin natin", "kunin mo na",
        "hintayin nyo ko", "ingat sa bush", "bantayan mo drake",
        "bakit ka solo", "paano natin tatalunin", "asan jungler natin",
        "dito ka lang", "doon sila lahat", "dyan sa gilid",
        "kase naman", "nmn pre", "hndi ko abot", "wla akong ult", "wlang bantay",
        "hayst talo", "haynako", "jusko naman", "awit sayo",
    ],
    "id": [
        "wkwk", "wkwkwk", "anjir", "anjing", "bangsat", "goblok", "tolol",
        "bacot", "kontol", "memek", "cok", "cuk", "asu", "ampas", "beban",
        "gak ada", "nggak bisa", "ga usah", "gak kuat", "ga jelas",
        "bantu atas", "bantu bawah", "tolong sini", "sini cepat",
        "jangan maju", "jangan mati", "jangan ngefeed", "jangan bacot",
        "tunggu gua", "ikut gua", "gua masuk", "gue gendong", "lu ngapain",
        "lo mau kemana", "lu jaga tower", "bisa kok", "santai bang",
        "udah menang", "belum jadi item", "lagi farming", "terus dorong",
        "kalau berani maju", "kalo kalah mundur", "sama sama masuk",
        "parah banget", "sakit bgt", "mantap jiwa", "keren bang",
        "emang susah", "kok mati terus", "kenapa gak bantu", "gimana sih",
        "maju aja", "sikat aja", "habisin aja", "balik aja", "tahan dulu",
        "dong bang", "sih lu", "nih ambil", "tuh musuhnya",
        "ambil baron", "jaga naga", "kasih ward", "liat map woy",
        "mati mulu", "buta map", "ngapain sendirian", "serius dikit",
    ],
    "ms": [
        "jom", "wei", "weh", "lah", "la", "kot", "jer", "je", "saje", "saja",
        "takde", "tak ada", "tiada", "tak boleh", "tak payah", "tak nak",
        "awak kat mana", "saya datang", "hang pergi mana", "korang jaga",
        "diorang kat baron", "macam mana ni", "kenape tak datang",
        "ambik blue", "ambil merah", "dekat atas", "dekat bawah", "dekat sungai",
        "nak balik", "nak push", "nak lawan", "boleh menang", "boleh buat",
        "janganlah gaduh", "sabarlah", "tolonglah", "bantulah", "cepatlah",
        "bodoh", "babi", "pukimak", "kimak", "ccb", "lancau", "sohai", "cibai",
        "bengap", "teruk", "padu", "rilek", "kejap", "sekarang", "mati lagi",
        "kat sini", "kat sana", "kat atas", "kat bawah", "kat tengah",
        "buat apa tu", "jaga diri", "lari cepat", "masuk sekali",
        "kalah teruk", "menang mudah", "serang sekarang", "balik dulu",
        "beli barang", "tunggu kejap", "jangan kejar", "bagi aku",
        "musuh hilang", "taruh ward", "bantu tengah", "gank atas wei",
    ],
    "vi": [
        "khong co", "ko co", "k co", "duoc roi", "dc roi", "khong duoc",
        "giup voi", "giup toi", "giup minh", "ra giup", "phu tao",
        "ngu vkl", "ngu vcl", "dcm", "clm", "dmm", "vl", "oc cho",
        "thang nay", "thang kia", "tao len", "minh ra", "anh oi", "em oi",
        "chua co ult", "het flash", "het mana", "mat toc bien",
        "danh di", "giet no", "chay di", "lui lai", "ve di", "ra day",
        "thua roi", "thang chac", "dau hang", "phat gank",
        "rung oi", "an rong", "an baron", "an su gia", "xong roi",
        "qua manh", "qua yeu", "chet roi", "het mau", "nhanh len",
        "choi di", "len di", "xuong di", "vao di", "ra di",
        "day tru", "giu linh", "cam mat", "pha mat", "bat no",
        "dung danh", "dung lao", "dung chet", "cho ty", "doi tao",
        "nha anh em", "nhe ban", "di may ong", "sao vay", "lam gi the",
        "no o tren", "no o duoi", "no o giua", "mat tich roi",
        "tap trung", "giao tranh", "day le", "ket thuc luon",
    ],
}


def make_short_slices(sentences: list[str], rng: random.Random, count: int) -> list[str]:
    out: list[str] = []
    if not sentences:
        return out
    for _ in range(count):
        s = rng.choice(sentences)
        toks = extract_tokens(s)
        if len(toks) <= 2:
            out.append(" ".join(toks))
            continue
        k = rng.randint(2, min(5, len(toks)))
        start = rng.randint(0, len(toks) - k)
        out.append(" ".join(toks[start : start + k]))
    return out


def make_code_switched(sentences: list[str], rng: random.Random, count: int, is_english: bool = False) -> list[str]:
    out: list[str] = []
    if not sentences:
        return out
    for _ in range(count):
        s = rng.choice(sentences)
        toks = extract_tokens(s)
        if not toks:
            continue
        k = rng.randint(1 if not is_english else 2, min(5, len(toks)))
        start = rng.randint(0, len(toks) - k)
        frag = toks[start : start + k]
        # Inject 1 or 2 LoL neutral English terms (plus short code-switch fillers for SEA)
        n_inject = rng.choice([1, 1, 2])
        pool = LOL_NEUTRAL_TERMS if is_english else (LOL_NEUTRAL_TERMS + CODE_SWITCH_FILLERS)
        for _ in range(n_inject):
            term = rng.choice(pool)
            pos = rng.randint(0, len(frag))
            frag.insert(pos, term)
        out.append(" ".join(frag))
    return out


def load_eval_tsv(path: Path) -> list[tuple[str, str, str]]:
    rows: list[tuple[str, str, str]] = []
    with open(path, "r", encoding="utf-8") as f:
        header = next(f, None)
        for line in f:
            line = line.rstrip("\n")
            if not line:
                continue
            label, cat, text = line.split("\t", 2)
            rows.append((label, cat, text))
    return rows


def quantize_weights_int8(coef: np.ndarray, intercept: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Per-class symmetric Int8 quantization -> (weights_int8[num_buckets, num_classes], scales[num_classes], biases[num_classes])."""
    num_classes, num_buckets = coef.shape
    scales = np.zeros(num_classes, dtype=np.float32)
    q_weights = np.zeros((num_buckets, num_classes), dtype=np.int8)
    for c in range(num_classes):
        max_abs = float(np.max(np.abs(coef[c])))
        scale = (max_abs / 127.0) if max_abs > 1e-12 else 1.0
        scales[c] = np.float32(scale)
        q = np.clip(np.rint(coef[c] / scale), -127, 127).astype(np.int8)
        q_weights[:, c] = q
    biases = intercept.astype(np.float32)
    return q_weights, scales, biases


def predict_quantized(texts: list[str], q_weights: np.ndarray, scales: np.ndarray, biases: np.ndarray, num_buckets: int) -> tuple[np.ndarray, np.ndarray]:
    num_classes = len(scales)
    probs = np.zeros((len(texts), num_classes), dtype=np.float64)
    preds = np.zeros(len(texts), dtype=np.int32)
    for idx, text in enumerate(texts):
        feats = hash_text_features(text, num_buckets)
        logits = biases.astype(np.float64).copy()
        for b, val in feats.items():
            row = q_weights[b]
            for c in range(num_classes):
                logits[c] += val * (float(row[c]) * float(scales[c]))
        m = np.max(logits)
        exps = np.exp(logits - m)
        p = exps / np.sum(exps)
        probs[idx] = p
        preds[idx] = int(np.argmax(p))
    return preds, probs


def save_lid1_binary(path: Path, q_weights: np.ndarray, scales: np.ndarray, biases: np.ndarray) -> None:
    num_buckets, num_classes = q_weights.shape
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as f:
        # 32-byte header
        f.write(MAGIC)
        f.write(
            struct.pack(
                "<7I",
                FORMAT_VERSION,
                num_classes,
                num_buckets,
                MIN_NGRAM,
                MAX_NGRAM,
                int(round(WORD_WEIGHT * 100)),
                int(round(BIGRAM_WEIGHT * 100)),
            )
        )
        # Per-class biases & scales
        f.write(struct.pack(f"<{num_classes}f", *biases.tolist()))
        f.write(struct.pack(f"<{num_classes}f", *scales.tolist()))
        # Bucket-major int8 weights
        f.write(q_weights.tobytes(order="C"))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data-dir", type=Path, default=Path("/tmp/lid_data"))
    parser.add_argument("--eval-tsv", type=Path, default=Path("scripts/eval_lol_chat.tsv"))
    parser.add_argument("--out", type=Path, default=Path("Sources/InGameTranslateCore/Resources/latin_lid_model.bin"))
    parser.add_argument("--buckets", type=int, default=65536)
    parser.add_argument("--c", type=float, default=4.0)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    rng = random.Random(args.seed)
    t0 = time.perf_counter()

    # 1. Load Tatoeba corpora
    print("Loading Tatoeba corpora...")
    raw_by_lang = {
        "en": load_tatoeba(args.data_dir / "eng.tsv.bz2", 60000, rng, ascii_fold=False),
        "tl": load_tatoeba(args.data_dir / "tgl.tsv.bz2", 60000, rng, ascii_fold=False),
        "id": load_tatoeba(args.data_dir / "ind.tsv.bz2", 60000, rng, ascii_fold=False),
        "ms": load_tatoeba(args.data_dir / "zsm.tsv.bz2", 60000, rng, ascii_fold=False),
        "vi": load_tatoeba(args.data_dir / "vie.tsv.bz2", 60000, rng, ascii_fold=True),
    }
    for k, v in raw_by_lang.items():
        print(f"  {k}: {len(v)} sentences")

    # 2. Strict 85% train / 15% held-out test split BEFORE any augmentation
    train_texts: list[str] = []
    train_labels: list[int] = []
    test_full_texts: list[str] = []
    test_full_labels: list[int] = []
    test_short_texts: list[str] = []
    test_short_labels: list[int] = []

    eval_rows = load_eval_tsv(args.eval_tsv)
    eval_norm_set = {" ".join(extract_tokens(text)) for _, _, text in eval_rows}

    for lang in CLASSES:
        c_idx = CLASS_TO_IDX[lang]
        # Exclude any accidental exact overlap with eval_lol_chat.tsv
        sents = [s for s in raw_by_lang[lang] if " ".join(extract_tokens(s)) not in eval_norm_set]
        split = int(len(sents) * 0.85)
        tr = sents[:split]
        te = sents[split:]

        # Held-out test: cap at 1500 per lang so metrics are balanced
        te_sample = te[:1500]
        test_full_texts.extend(te_sample)
        test_full_labels.extend([c_idx] * len(te_sample))

        te_short = make_short_slices(te_sample, rng, min(1000, len(te_sample)))
        test_short_texts.extend(te_short)
        test_short_labels.extend([c_idx] * len(te_short))

        # Training set: balance base + short slices + LoL code-switching + domain register seeds
        target_base = 24000
        if len(tr) >= target_base:
            tr_base = tr[:target_base]
        else:
            # Oversample smaller corpora (e.g. Malay zsm) moderately
            tr_base = tr[:]
            while len(tr_base) < target_base:
                tr_base.append(rng.choice(tr))

        tr_short = make_short_slices(tr, rng, 10000)
        tr_cs = make_code_switched(tr, rng, 9000, is_english=(lang == "en"))

        # Domain seeds (repeated modestly so chat register/enclitics are well-represented)
        seeds = [s for s in DOMAIN_SEEDS[lang] if " ".join(extract_tokens(s)) not in eval_norm_set]
        tr_domain: list[str] = []
        pool = LOL_NEUTRAL_TERMS if lang == "en" else (LOL_NEUTRAL_TERMS + CODE_SWITCH_FILLERS)
        for s in seeds:
            tr_domain.extend([s] * 20)
            # Also combine domain seeds with 1-2 LoL/code-switch terms
            for _ in range(12):
                term = rng.choice(pool)
                if rng.random() < 0.5:
                    tr_domain.append(f"{s} {term}")
                else:
                    tr_domain.append(f"{term} {s}")
            if lang != "en":
                for _ in range(6):
                    t1 = rng.choice(LOL_NEUTRAL_TERMS)
                    t2 = rng.choice(CODE_SWITCH_FILLERS)
                    tr_domain.append(f"{s} {t1} {t2}")

        combined = tr_base + tr_short + tr_cs + tr_domain
        train_texts.extend(combined)
        train_labels.extend([c_idx] * len(combined))

    print(f"Total training examples: {len(train_texts)} (counts: {Counter(train_labels)})")
    print(f"Building sparse feature matrix (buckets={args.buckets})...")
    X_train = build_csr_matrix(train_texts, args.buckets)
    y_train = np.array(train_labels, dtype=np.int32)

    X_test_full = build_csr_matrix(test_full_texts, args.buckets)
    y_test_full = np.array(test_full_labels, dtype=np.int32)

    X_test_short = build_csr_matrix(test_short_texts, args.buckets)
    y_test_short = np.array(test_short_labels, dtype=np.int32)

    eval_texts = [t for _, _, t in eval_rows]
    eval_labels = np.array([CLASS_TO_IDX[l] for l, _, _ in eval_rows], dtype=np.int32)
    X_eval = build_csr_matrix(eval_texts, args.buckets)

    print(f"Training LogisticRegression (C={args.c})...")
    clf = LogisticRegression(
        C=args.c,
        max_iter=300,
        solver="lbfgs",
    )
    clf.fit(X_train, y_train)
    print(f"Fit complete in {time.perf_counter() - t0:.1f}s")

    # Float32 evaluation
    pred_full_f32 = clf.predict(X_test_full)
    pred_short_f32 = clf.predict(X_test_short)
    pred_eval_f32 = clf.predict(X_eval)

    print("\n=== Float32 Held-out Tatoeba Full Sentences ===")
    print(classification_report(y_test_full, pred_full_f32, target_names=CLASSES, digits=4))
    print("=== Float32 Held-out Tatoeba Short 2-5 Word Slices ===")
    print(classification_report(y_test_short, pred_short_f32, target_names=CLASSES, digits=4))
    print("=== Float32 Held-out LoL Chat Benchmark (150 lines, zero overlap) ===")
    print(classification_report(eval_labels, pred_eval_f32, target_names=CLASSES, digits=4))

    # Quantize to Int8 and re-verify
    q_weights, scales, biases = quantize_weights_int8(clf.coef_, clf.intercept_)
    pred_full_q, _ = predict_quantized(test_full_texts, q_weights, scales, biases, args.buckets)
    pred_short_q, _ = predict_quantized(test_short_texts, q_weights, scales, biases, args.buckets)
    pred_eval_q, probs_eval_q = predict_quantized(eval_texts, q_weights, scales, biases, args.buckets)

    print("=== Int8 Quantized Held-out Summary ===")
    print(f"  Tatoeba Full  macro-F1: {f1_score(y_test_full, pred_full_q, average='macro'):.4f} (acc {np.mean(pred_full_q == y_test_full):.4f})")
    print(f"  Tatoeba Short macro-F1: {f1_score(y_test_short, pred_short_q, average='macro'):.4f} (acc {np.mean(pred_short_q == y_test_short):.4f})")
    print(f"  LoL Chat Eval macro-F1: {f1_score(eval_labels, pred_eval_q, average='macro'):.4f} (acc {np.mean(pred_eval_q == eval_labels):.4f})")
    print("Confusion matrix (rows=true, cols=pred) [en, tl, id, ms, vi]:")
    print(confusion_matrix(eval_labels, pred_eval_q))

    errors = []
    for (true_l, cat, text), p_idx, p_vec in zip(eval_rows, pred_eval_q, probs_eval_q):
        if CLASSES[p_idx] != true_l:
            errors.append((true_l, CLASSES[p_idx], float(p_vec[p_idx]), float(p_vec[CLASS_TO_IDX[true_l]]), text))
    print(f"\nLoL Chat Eval Errors ({len(errors)}/{len(eval_rows)}):")
    for t_l, p_l, p_pred, p_true, txt in errors:
        print(f"  true={t_l} pred={p_l} (p_pred={p_pred:.3f}, p_true={p_true:.3f}) | {txt}")

    save_lid1_binary(args.out, q_weights, scales, biases)
    size_bytes = args.out.stat().st_size
    print(f"\nSaved binary model to {args.out} ({size_bytes:,} bytes = {size_bytes / 1024:.1f} KB)")

    # Export held-out Tatoeba test splits so the Swift benchmark compares old vs new on identical data.
    for fname, texts, labels in [
        ("heldout_tatoeba_full.tsv", test_full_texts, test_full_labels),
        ("heldout_tatoeba_short.tsv", test_short_texts, test_short_labels),
    ]:
        out_tsv = args.data_dir / fname
        with open(out_tsv, "w", encoding="utf-8") as f:
            f.write("label\ttext\n")
            for txt, lbl in zip(texts, labels):
                clean_txt = txt.replace("\t", " ").replace("\n", " ")
                f.write(f"{CLASSES[lbl]}\t{clean_txt}\n")
        print(f"Exported held-out eval split to {out_tsv} ({len(texts)} lines)")

    # Print golden parity vectors for Swift unit tests
    golden_samples = [
        "pinapatay moko be",
        "i am jst gon roam",
        "veigar is still too weak",
        "nagfafarm lang jungler",
        "anjing jungler gak pernah gank",
        "jom ambush kat bush ni",
        "giup mid voi rung oi",
        "mages are broken this patch",
    ]
    _, g_probs = predict_quantized(golden_samples, q_weights, scales, biases, args.buckets)
    print("\n=== Golden Parity Vectors (Int8 model) ===")
    for s, pv in zip(golden_samples, g_probs):
        probs_str = ", ".join(f"{c}:{pv[i]:.5f}" for i, c in enumerate(CLASSES))
        print(f"  {s!r} -> [{probs_str}]")


if __name__ == "__main__":
    main()
