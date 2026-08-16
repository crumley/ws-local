# Ward store internals

This directory marks the workspace root for the `ward` CLI and holds store mechanics: the
staging area for atomic writes (`tmp/`); the store write lock (`store.lock`), which appears
only while a write is in flight and names its holder — a lock whose holder is gone is taken
over automatically, and `ward doctor` names its state; local usage telemetry
(`telemetry/`, untracked — local and personal, it never leaves the workspace); and Ward's own
bookkeeping — `baselines.md`, the fingerprints of what Ward installed, which is how an upgrade
tells customized from untouched. Nothing in it is meant to be edited by hand.
