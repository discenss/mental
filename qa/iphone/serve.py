"""Loopback API for the iPhone tests. Use a fresh SQLite database and synthetic accounts."""
import json
import os
import secrets
import sys
import uuid
from pathlib import Path


def main() -> None:
    import uvicorn

    backend = Path(__file__).resolve().parents[2] / "backend"
    sys.path.insert(0, str(backend))
    directory = Path(os.environ["VERGE_QA_DIR"]).resolve()
    database = directory / "ci.db"
    output = directory / "local.json"
    if not database.is_file() or database.is_symlink() or output.exists():
        raise SystemExit("Prepare a new VERGE_QA_DIR with migrations and content. See docs/RUNBOOK.md.")
    os.environ.update(
        DATABASE_URL="sqlite:///" + str(database),
        JWT_SECRET=secrets.token_hex(36),
        LLM_PROVIDER="openai",
        OPENAI_API_KEY="unit-test",
        ANTHROPIC_API_KEY="",
        APNS_KEY_PATH="",
    )
    from app import programs
    from app.database import SessionLocal
    from app.main import app
    from app.services import ai, auth, identity, mirror, progression

    def fake_question(question):
        if question.history:
            raise ValueError("simulate provider failure on the second turn")
        return mirror.Question(
            caption="Мои планы", words="Что вам сегодня особенно важно сохранить?",
            scene="compass", close=False,
        )

    mirror.generate = fake_question
    ai._chat = lambda *args, **kwargs: '{"action":"map","signals":[]}'
    accounts = {}
    with SessionLocal() as db:
        codes = [m.program_code or m.code for m in programs.catalog(db)]
        if len(codes) != 10:
            raise SystemExit("Expected 10 programs")
        labels = ["catalog", "demo", "active"] + ["start-" + c for c in codes] + ["walk-" + c for c in codes] + ["routes"]
        for label in labels:
            uid = identity.resolve_or_create(db, "ios", str(uuid.uuid4())).id
            if label.startswith("walk-"):
                progression.enroll(db, uid, label[5:], mode="test")
            elif label == "active":
                # Keep an active route for UI tests even after the 42-day walkthrough.
                progression.enroll(db, uid, "BOUND", mode="test")
            accounts[label] = {"uid": uid, "token": auth.issue_token(uid)["access_token"]}

    config = dict(base="http://127.0.0.1:49751", catalog=codes, walk=codes, accounts=accounts)
    with os.fdopen(os.open(output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as stream:
        json.dump(config, stream)
    print(f"TEST_RUNNER_VERGE_LIVE_CONFIG={output}", flush=True)
    uvicorn.run(app, port=49751, host="127.0.0.1", access_log=False)


if __name__ == "__main__":
    main()
