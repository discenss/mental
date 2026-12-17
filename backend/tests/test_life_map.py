import json

import pytest
from fastapi.testclient import TestClient

from app.config import settings
from app.main import app
from app.services import ai, auth

client = TestClient(app)
base = "/api/v1/life-map"
body = {"consent": True, "provider": "openai",
        "question": "Как ты понимаешь, что для тебя ссора закончилась?",
        "answer": "Когда мы опять нормально разговариваем."}


@pytest.fixture
def account(monkeypatch):
    monkeypatch.setattr(settings, "jwt_secret", "local-only-life-map-test-secret-123456789")
    monkeypatch.setattr(settings, "llm_provider", "openai")
    monkeypatch.setattr(settings, "openai_api_key", "test-only")
    monkeypatch.setattr(ai, "_chat", lambda *a, **kw: pytest.fail("unexpected provider call"))
    return {"Authorization": "Bearer " + auth.issue_token(11)["access_token"]}


def test_private_and_opt_in(account, monkeypatch):
    assert client.get(base + "/assistant").status_code == 401
    assert client.post(base + "/reflect", json=body).status_code == 401
    assert client.get(base + "/assistant", headers=account).json() == {"provider": "openai"}
    for change, status in [({"consent": False}, 403), ({"consent": "yes"}, 422),
                           ({"provider": "anthropic"}, 403), ({"answer": "   "}, 422),
                           ({"answer": "я" * 6001}, 422), ({"history": []}, 422),
                           ({"detail": "чужое"}, 422)]:
        result = client.post(base + "/reflect", headers=account, json={**body, **change})
        assert result.status_code == status
        assert body["answer"] not in result.text and "яяяя" not in result.text
        if status == 422:
            assert result.headers["cache-control"] == "no-store"
    monkeypatch.setattr(settings, "openai_api_key", "")
    assert client.get(base + "/assistant", headers=account).json() == {"provider": None}
    assert client.post(base + "/reflect", json=body, headers=account).status_code == 503


def test_one_question_only(account, monkeypatch):
    calls = []
    def reply(system, user, tier):
        calls.append((tier, json.loads(user)))
        return json.dumps({"action": "clarify", "probe": "meaning", "phrase": "нормально"})
    monkeypatch.setattr(ai, "_chat", reply)
    first = client.post(base + "/reflect", headers=account, json=body)
    q = first.json()["follow_up"]
    assert "«нормально»" in q and q.count("?") == 1
    assert calls == [("analytics", {"answer": body["answer"], "question": body["question"]})]
    second = client.post(base + "/reflect", headers=account, json={
        **body, "follow_up": q, "detail": "Когда оба можем сказать, что важно."})
    assert second.json() == {"action": "map", "signals": []}
    assert second.headers["cache-control"] == "no-store"


def test_evidence_required_and_not_returned(account, monkeypatch):
    payload = {**body, "answer": "Люблю работу, но мне тяжело к вечеру.",
               "follow_up": "Что для тебя здесь важно?", "detail": "Боюсь сорвать срок."}
    def reply(*args, **kw):
        return json.dumps({"action": "map", "signals": [
            {"area":"work","tone":"resource","source":"answer","evidence":"Люблю работу"},
            {"area":"work","tone":"strain","source":"detail","evidence":"Боюсь сорвать срок."},
            {"area":"self","tone":"strain","source":"answer","evidence":"я не справлюсь"},
            {"area":"money","tone":"strain","source":"detail","evidence":"Люблю работу"}]})
    monkeypatch.setattr(ai, "_chat", reply)
    result = client.post(base + "/reflect", headers=account, json=payload)
    assert result.json() == {"action": "map", "signals": [
        {"area":"work","tone":"resource"}, {"area":"work","tone":"strain"}]}


@pytest.mark.parametrize("unsafe", [
    "not JSON", '{"action":"clarify","probe":"meaning","phrase":"придумал"}',
    '{"action":"map","diagnosis":"hidden"}', '{"action":"other"}',
    '{"action":"map","signals":[{"area":"unknown","tone":"strain","source":"answer","evidence":"мы"}]}',
])
def test_untrusted_output_is_not_displayed(account, monkeypatch, unsafe):
    monkeypatch.setattr(ai, "_chat", lambda *a, **kw: unsafe)
    result = client.post(base + "/reflect", headers=account, json=body)
    assert result.status_code == 503
    assert unsafe not in result.text and body["answer"] not in result.text


def test_support_takes_priority_and_errors_are_private(account, monkeypatch):
    monkeypatch.setattr(ai, "_chat", lambda *a, **kw: '{"action":"support"}')
    assert client.post(base + "/reflect", headers=account, json=body).json() == {
        "action": "support", "signals": []}
    def unavailable(*args, **kwargs):
        raise RuntimeError(body["answer"])
    monkeypatch.setattr(ai, "_chat", unavailable)
    response = client.post(base + "/reflect", headers=account, json=body)
    assert response.status_code == 503 and body["answer"] not in response.text


review_path = base + "/review"
review = {"consent": True, "provider": "openai", "entries": [
    {"number": 4, "parts": ["К вечеру я устаю", "🕯 Работаю до ночи"]},
    {"number": 14, "parts": ["Всё беру на себя"]}]}


def test_review_has_its_own_consent_and_bounds(account):
    assert client.post(review_path, json=review).status_code == 401
    for change, status in [
        ({"consent": False}, 403), ({"consent": "true"}, 422), ({"provider": "anthropic"}, 403),
        ({"provider": "demo"}, 422), ({"history": review["entries"]}, 422),
        ({"entries": [{**review["entries"][0], "question": "Не передаётся"}, review["entries"][1]]}, 422),
        ({"entries": []}, 422), ({"entries": review["entries"][:1] * 2}, 422),
        ({"entries": [{**review["entries"][0], "parts": [" "]}, review["entries"][1]]}, 422),
        ({"entries": [{"number": n, "parts": ["я" * 6000]} for n in range(1,10)]}, 422)
    ]:
        r = client.post(review_path, headers=account, json={**review, **change})
        assert r.status_code == status
        assert r.headers["cache-control"] == "no-store"
        assert "Работаю" not in r.text and "яяяя" not in r.text


def test_review_validates_source_and_does_not_return_text(account, monkeypatch):
    def reply(system, user, tier):
        assert tier == "analytics" and json.loads(user) == {"entries": review["entries"]}
        valid = {"number": 4, "part": 1, "quote": "Работаю до ночи", "topic": "load", "area": "work"}
        return json.dumps({"evidence": [valid, valid, {**valid, "number": 14, "part": 0},
                                         {**valid, "number": 11}, {**valid, "number": 14, "quote": "выдумка"},
                                         {"number":14, "part":0, "quote":"Всё беру на себя", "topic":"help"}]})
    monkeypatch.setattr(ai, "_chat", reply)
    r = client.post(review_path, headers=account, json=review)
    assert r.status_code == 200 and r.headers["cache-control"] == "no-store"
    assert r.json() == {"references": [
        {"number":4, "part":1, "topic":"load", "area":"work",
         "offset":len("🕯 ".encode()), "length":len("Работаю до ночи".encode())},
        {"number":14, "part":0, "topic":"help", "area":None,
         "offset":0, "length":len("Всё беру на себя".encode())}]}


@pytest.mark.parametrize("bad", ["sensitive", '{"evidence": [], "advice": "sensitive"}',
    '{"evidence":[{"number":4,"part":0,"quote":"я устаю","topic":"sensitive"}]}'])
def test_review_rejects_unauthorised_model_text(account, monkeypatch, bad):
    monkeypatch.setattr(ai, "_chat", lambda *a, **kw: bad)
    r = client.post(review_path, headers=account, json=review)
    assert r.status_code == 503 and "sensitive" not in r.text and "устаю" not in r.text
    assert r.headers["cache-control"] == "no-store"


def test_local_quote_capitalization_is_restored_from_source(account, monkeypatch):
    monkeypatch.setattr(ai, "_chat", lambda *a, **kw: json.dumps(
        {"action": "clarify", "probe": "meaning", "phrase": "всё стало нормально"}))
    r = client.post(base + "/reflect", headers=account, json={**body, "answer": "Всё стало нормально."})
    assert "«Всё стало нормально»" in r.json()["follow_up"]
