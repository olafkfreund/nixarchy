"""Run from tests/voice-fallback.nix against the shipped voice code."""

import json

from omarchy_voice import client, engine, hearing, speech

for path in (speech.SPEECH_DIR, hearing.LIBRARY, hearing.MODELS):
    assert str(path).startswith("/run/current-system/sw/"), f"{path} is an Arch path"
assert not hearing.available() and not speech.speaks("alba", "en")

assert engine._session_voice() == ("en", None), engine._session_voice()

state = client.local_ai_state_dir()
state.mkdir(parents=True)
(state / "status.json").write_text(
    json.dumps(
        {
            "models": {
                "mine": {
                    "kind": "voice",
                    "voice_languages": ["en"],
                    "unit": "active",
                    "endpoint": "http://127.0.0.1:8123",
                }
            }
        }
    )
)
language, found = engine._session_voice()
assert language == "en" and found is not None, "the person's voice server was not found"
assert found.endpoint == "http://127.0.0.1:8123" and found.recipe == "mine", found
print("voice-fallback: no server gives none, and the person's own server is used")
