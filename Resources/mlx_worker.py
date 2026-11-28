#!/usr/bin/env python3
"""Persistent stdin/stdout JSON-lines worker for local Apple MLX translation (mlx-lm)."""
import json
import os
import sys
from pathlib import Path

try:
    import mlx_lm
    from mlx_lm import generate, load
except Exception as exc:
    sys.stdout.write(json.dumps({"ok": False, "error": f"Failed to import mlx_lm: {exc}"}) + "\n")
    sys.stdout.flush()
    sys.exit(1)

LOADED_MODEL_ID = None
LOADED_MODEL = None
LOADED_TOKENIZER = None


def is_model_cached(model_id: str) -> bool:
    hf_home = Path(os.environ.get("HF_HOME", Path.home() / ".cache/huggingface"))
    hub_dir = hf_home / "hub"
    folder_name = "models--" + model_id.replace("/", "--")
    snapshots = hub_dir / folder_name / "snapshots"
    return snapshots.is_dir() and any(snapshots.iterdir())


def ensure_model(model_id: str):
    global LOADED_MODEL_ID, LOADED_MODEL, LOADED_TOKENIZER
    if LOADED_MODEL_ID == model_id and LOADED_MODEL is not None:
        return LOADED_MODEL, LOADED_TOKENIZER
    LOADED_MODEL, LOADED_TOKENIZER = load(model_id)
    LOADED_MODEL_ID = model_id
    return LOADED_MODEL, LOADED_TOKENIZER


def build_hymt_content(source_code: str, text: str, pre_text: str, terms: list, context: list) -> str:
    # Tencent HY-MT1.5 officially trains Terminology Intervention and Context-Aware Translation on ZH <=> EN
    # using Chinese instructions, and trains XX <=> EN with the exact English segment instruction.
    if source_code.lower().startswith("zh"):
        sections = []
        if context:
            ctx_lines = "\n".join(c.strip() for c in context[-2:] if c and c.strip())
            if ctx_lines:
                sections.append(f"上文对话背景：\n{ctx_lines}")
        if terms:
            term_lines = "\n".join(
                f"{item['source']} 翻译成 {item['target']}"
                for item in terms
                if item.get("source") and item.get("target")
            )
            if term_lines:
                sections.append(f"参考下面的翻译：\n{term_lines}")
        if context and any(c and c.strip() for c in context[-2:]):
            sections.append(
                f"参考上面的信息，将以下文本翻译为英语，注意不需要翻译上文，只需要输出翻译后的结果，不要额外解释：\n{text}"
            )
        else:
            sections.append(
                f"将以下文本翻译为英语，注意只需要输出翻译后的结果，不要额外解释：\n{text}"
            )
        return "\n".join(sections)

    effective_text = pre_text if pre_text else text
    return f"Translate the following segment into English, without additional explanation.\n\n{effective_text}"


def build_instruction_content(source_lang: str, text: str, terms: list, context: list) -> str:
    sections = []
    if context:
        ctx_lines = "\n".join(f"- {c.strip()}" for c in context[-2:] if c and c.strip())
        if ctx_lines:
            sections.append(f"Recent chat context (for reference only, do not translate):\n{ctx_lines}")
    if terms:
        term_lines = "\n".join(
            f"- {item['source']} = {item['target']}"
            for item in terms
            if item.get("source") and item.get("target")
        )
        if term_lines:
            sections.append(f"League of Legends glossary:\n{term_lines}")
    sections.append(
        f"Translate the following {source_lang} League of Legends chat message into concise natural English, "
        f"without additional explanation or quotes.\n\n{text}"
    )
    return "\n\n".join(sections)


def build_prompt(
    tokenizer,
    model_id: str,
    source_lang: str,
    source_code: str,
    text: str,
    pre_text: str = "",
    terms: list | None = None,
    context: list | None = None,
) -> str:
    terms = terms or []
    context = context or []
    lower_id = model_id.lower()

    if "translategemma" in lower_id:
        effective_text = pre_text if (pre_text and not source_code.lower().startswith("zh")) else text
        try:
            messages = [{
                "role": "user",
                "content": [{
                    "type": "text",
                    "source_lang_code": source_code,
                    "target_lang_code": "en",
                    "text": effective_text,
                }],
            }]
            return tokenizer.apply_chat_template(messages, tokenize=False, add_generation_prompt=True)
        except Exception:
            pass

    if "hy-mt" in lower_id or "hymt" in lower_id:
        content = build_hymt_content(source_code, text, pre_text, terms, context)
    else:
        content = build_instruction_content(source_lang, text, terms, context)

    messages = [{"role": "user", "content": content}]
    if hasattr(tokenizer, "apply_chat_template"):
        try:
            return tokenizer.apply_chat_template(messages, tokenize=False, add_generation_prompt=True)
        except Exception:
            pass
    return content


def clean_output(raw: str) -> str:
    text = raw.strip()
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    if lines:
        text = lines[0]
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        text = text[1:-1].strip()
    return text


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
                model_id = req.get("model", "mlx-community/HY-MT1.5-1.8B-4bit")
                resp = {
                    "ok": True,
                    "model": model_id,
                    "cached": is_model_cached(model_id),
                    "loaded": LOADED_MODEL_ID == model_id,
                }
            elif op == "translate":
                model_id = req.get("model", "mlx-community/HY-MT1.5-1.8B-4bit")
                src_lang = req.get("from_name", "Southeast Asian")
                src_code = req.get("from_code", "tl")
                text = req.get("text", "")
                pre_text = req.get("pre_text", "")
                terms = req.get("terms") or []
                context = req.get("context") or []
                if not text:
                    resp = {"ok": False, "error": "Empty text"}
                else:
                    model, tokenizer = ensure_model(model_id)
                    prompt = build_prompt(
                        tokenizer,
                        model_id,
                        src_lang,
                        src_code,
                        text,
                        pre_text=pre_text,
                        terms=terms,
                        context=context,
                    )
                    raw_out = generate(model, tokenizer, prompt=prompt, max_tokens=72, verbose=False)
                    resp = {"ok": True, "translation": clean_output(raw_out)}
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
