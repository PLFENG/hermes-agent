"""Every persona generation this checkout ever shipped must upgrade in place.

The upgrade gate in ``hermes_cli.config._ensure_default_soul_md`` recognizes auto-seeded old text by
a SHA-256 digest stored in ``_LEGACY_SOUL_HASHES`` (the old prompt texts are no longer kept in the
source tree, only their digests). These tests pin the mechanism and the current default's behaviour.
"""

from hermes_cli import default_soul
from hermes_cli.config import _ensure_default_soul_md


def test_historical_hash_registry_is_present():
    assert default_soul._LEGACY_SOUL_HASHES


def test_registered_historical_generation_is_upgraded(tmp_path, monkeypatch):
    old_text = "old auto-seeded persona generation"
    monkeypatch.setattr(
        default_soul,
        "_LEGACY_SOUL_HASHES",
        frozenset({default_soul._soul_digest(old_text)}),
    )
    soul = tmp_path / "SOUL.md"
    soul.write_text(old_text, encoding="utf-8")
    assert default_soul.is_legacy_template_soul(old_text)
    _ensure_default_soul_md(tmp_path)
    assert soul.read_text(encoding="utf-8").strip() == default_soul.DEFAULT_SOUL_MD.strip()


def test_current_default_is_not_treated_as_legacy(tmp_path):
    soul = tmp_path / "SOUL.md"
    soul.write_text(default_soul.DEFAULT_SOUL_MD, encoding="utf-8")
    assert not default_soul.is_legacy_template_soul(default_soul.DEFAULT_SOUL_MD)
    _ensure_default_soul_md(tmp_path)
    assert soul.read_text(encoding="utf-8") == default_soul.DEFAULT_SOUL_MD


def test_user_custom_persona_is_never_touched(tmp_path):
    soul = tmp_path / "SOUL.md"
    soul.write_text("我是我自己的助手，别动。", encoding="utf-8")
    _ensure_default_soul_md(tmp_path)
    assert soul.read_text(encoding="utf-8") == "我是我自己的助手，别动。"
