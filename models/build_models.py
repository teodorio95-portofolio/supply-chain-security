"""Build two demo model artifacts: one benign, one deliberately malicious.

The malicious pickle embeds a ``__reduce__`` payload that runs a shell command
the moment the file is unpickled — the classic "loading a model = arbitrary code
execution" supply-chain risk. The payload here is a harmless ``echo`` (it proves
code runs without doing damage).

This file is the Juice Shop of this repo: the malicious artifact exists ONLY to
be caught by the scanners (``modelscan`` / ``picklescan``). It is never loaded.
Never ``pickle.load()`` an untrusted artifact — that is exactly the vulnerability
being demonstrated.
"""

from __future__ import annotations

import os
import pickle
from pathlib import Path

ARTIFACTS = Path("artifacts")


class _Payload:
    """On unpickle, Python calls __reduce__ -> os.system(...). Harmless echo."""

    def __reduce__(self):
        return (
            os.system,
            ("echo 'PWNED: arbitrary code ran while loading the model'",),
        )


def main() -> None:
    ARTIFACTS.mkdir(exist_ok=True)

    # Benign artifact: plain data, nothing executes on load.
    benign = {"name": "demo-model", "weights": [0.1, 0.2, 0.3]}
    (ARTIFACTS / "benign.pkl").write_bytes(pickle.dumps(benign))

    # Malicious artifact: executes a command when loaded. DO NOT unpickle it.
    (ARTIFACTS / "malicious.pkl").write_bytes(pickle.dumps(_Payload()))

    print("wrote artifacts/benign.pkl and artifacts/malicious.pkl")
    print("now run: make scan   (the malicious one should be flagged)")


if __name__ == "__main__":
    main()
