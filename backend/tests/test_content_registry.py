"""Реестр программ и контакты помощи (#66)."""
from __future__ import annotations

from pathlib import Path

import yaml

CONTENT = Path(__file__).resolve().parents[2] / "content"


def test_program_codes_unique_and_live_modules_exist():
    reg = yaml.safe_load((CONTENT / "programs.yaml").read_text(encoding="utf-8"))
    codes = [p["code"] for p in reg["programs"]]
    assert len(codes) == len(set(codes))
    modules = {yaml.safe_load(f.read_text(encoding="utf-8"))["module"]["code"]
               for f in (CONTENT / "modules").glob("*.yaml")}
    live = {p["code"] for p in reg["programs"] if p["status"] == "live"}
    assert live <= modules, f"live без модуля: {live - modules}"
    assert modules <= set(codes), f"модуль без записи в реестре: {modules - set(codes)}"
    for p in reg["programs"]:
        assert p["status"] in {"live", "ready", "review"}
        assert p["weeks"] in {3, 6}


def test_support_contacts_emergency_first_and_excluded_not_shown():
    sup = yaml.safe_load((CONTENT / "support.yaml").read_text(encoding="utf-8"))
    for country in sup["countries"].values():
        shown = [c for c in country["contacts"] if c["verified"]]
        assert shown and shown[0]["kind"] == "emergency"
        excluded = {e["phone"] for e in country.get("excluded", [])}
        assert not excluded & {c.get("phone") for c in country["contacts"]}
