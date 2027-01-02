import pytest
from fastapi.testclient import TestClient
from app.config import settings
from app.main import app
from app.services import auth, mirror, private_limits

client = TestClient(app)
url = "/api/v1/zerkalo/question"
round_data = {"topic": "Не знаю, как сообщить о переносе встречи.", "focus": "",
              "history": [], "choices": ["Что вас останавливает?"]}
body = {"consent": True, "provider": "openai", "round": round_data}
sample = {"words": "Что вам важно сказать о переносе встречи?",
          "scene": "talk", "close": True, "caption": "Мои слова"}


@pytest.fixture
def login(monkeypatch):
    monkeypatch.setattr(settings, "jwt_secret", "local-ephemeral-secret-for-testing-mirror")
    monkeypatch.setattr(settings, "llm_provider", "openai")
    monkeypatch.setattr(settings, "openai_api_key", "fake")
    monkeypatch.setattr(private_limits, "turns", private_limits.Budget(2, 3, 4, 1))
    monkeypatch.setattr(mirror, "generate", lambda _: pytest.fail("must not call the model"))
    return {"Authorization": "Bearer " + auth.issue_token(1)["access_token"]}


def test_privacy(login):
    assert client.post(url, json=body).status_code == 401
    for change, code in [({"consent": False}, 403), ({"provider": "anthropic"}, 403),
                         ({"consent": "true"}, 422), ({"round": {**round_data, "topic": " "}}, 422),
                         ({"round": {**round_data, "history": [None] * 6}}, 422),
                         ({"round": {**round_data, "diary": "private"}}, 422)]:
        result = client.post(url, json={**body, **change}, headers=login)
        assert result.status_code == code
        assert result.headers["cache-control"] == "no-store"
        assert "private" not in result.text and round_data["topic"] not in result.text


def test_first_last_budget(login, monkeypatch):
    row = {"question": "Что вы выбрали?", "answer": "Встречу", "scene": "paths"}
    seen = []

    def model(data):
        seen.append(data)
        return mirror.Question(**{**sample, "close": not data.history})
    monkeypatch.setattr(mirror, "generate", model)
    for n in (0, 5):
        r = client.post(url, headers=login, json={**body, "round": {**round_data, "history": [row] * n}})
        assert r.json() == {**sample, "close": n == 5}
        assert r.headers["cache-control"] == "no-store"
    assert client.post(url, json=body, headers=login).status_code == 429
    assert len(seen) == 2


@pytest.mark.parametrize("unsafe", [{"words": "Объясните это без вопроса."}, {"words": "И как? Почему?"},
                                    {"scene": "external"}, {"caption": "<script>"}, {"extra": "private"}])
def test_provider_fallback(login, monkeypatch, unsafe):
    monkeypatch.setattr(mirror, "generate", lambda data: mirror.Question(**{**sample, **unsafe}))
    r = client.post(url, json=body, headers=login)
    assert r.status_code == 503
    assert round_data["topic"] not in r.text and "private" not in r.text
