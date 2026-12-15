"""Upstream updates are permanently disabled in this checkout.

Why: this is a deeply customised fork, not a tracking copy of upstream. The built-in persona
(``SOUL.md`` / ``AGENTS.md`` / ``DEFAULT_SOUL_MD`` / ``DEFAULT_AGENT_IDENTITY``), the prompt-surface
snapshots, the scanning policy and the optional-skill texts all differ from ``origin/main``.
``hermes update`` fast-forwards the working tree onto upstream (stash-and-drop or stash-and-restore
depending on the mode), so running it silently overwrites those changes.

Every update entry point therefore refuses and points at the manual path:

* ``hermes update`` (any flag) — :func:`hermes_cli.main.cmd_update`
* ``/update`` inside the CLI session — ``cli_commands_mixin._handle_update_command`` /
  ``cli_loops_mixin._cmd_update``
* ``/update`` on a messaging gateway — ``gateway.slash_commands._handle_update_command``
* passive banner/version checks — ``updates.check`` defaults to ``False`` in
  ``hermes_cli.config_defaults``

To sync upstream by hand, see ``DEPLOY_LINUX.md`` § 上游代码同步（手动）.
"""

UPSTREAM_UPDATES_DISABLED = True

_MESSAGE = (
    "本定制版已禁用上游更新：`hermes update` 会把工作区快进到上游，覆盖本仓库的人设、提示词和策略改动。"
    "\n如需同步上游，请手动 `git fetch upstream` 后 `git cherry-pick` 或 `git merge`，并逐项复核冲突；"
    "步骤见 DEPLOY_LINUX.md § 10（上游代码同步）。"
    "\nUpstream updates are disabled in this fork: `hermes update` would fast-forward this tree onto "
    "upstream and overwrite the local persona/prompt/policy changes."
)


def refusal_message() -> str:
    """The user-facing refusal text (Chinese first, English second)."""
    return _MESSAGE
