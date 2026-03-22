#!/usr/bin/env python3
"""Minimal Ollama client for LuxOps Copilot automation."""

import json
import sys

import requests

OLLAMA_URL = "http://localhost:11434/api/generate"
MODEL = "luxops"


def ask(prompt: str) -> str:
    payload = {"model": MODEL, "prompt": prompt, "stream": False}
    r = requests.post(OLLAMA_URL, json=payload, timeout=300)
    r.raise_for_status()
    return r.json()["response"]


if __name__ == "__main__":
    prompt = " ".join(sys.argv[1:]).strip()
    if not prompt:
        print("Usage: local_llm.py '<prompt>'", file=sys.stderr)
        sys.exit(1)
    print(ask(prompt))
