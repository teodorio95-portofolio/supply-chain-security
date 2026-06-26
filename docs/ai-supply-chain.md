# AI model supply chain: the same chain, a sharper threat

## Why a model is a supply-chain artifact (and a dangerous one)

You pull a model the way you pull an image — from Hugging Face, an MLflow
registry, a teammate's `.pkl`. The supply-chain question is identical to the one
for container images: **can I prove this exact model came from a trusted source,
unaltered, before I use it?**

But models are worse than images in one specific way: **many model formats run
arbitrary code the moment you load them.** There is no sandbox by default.

| Format | How code executes on load |
|--------|---------------------------|
| **Pickle** (`.pkl`, `joblib`) | `__reduce__` is called during `pickle.load()` — attacker controls what runs |
| **PyTorch** (`.pt`, `.bin`) | `torch.load` uses pickle under the hood (unless `weights_only=True`) |
| **Keras / HDF5** (`.h5`) | `Lambda` layers can carry arbitrary Python |
| **TensorFlow SavedModel** | custom ops / `tf.io` ops can touch the filesystem |

`safetensors` exists precisely because it is **data-only** (no code path), and is
the safe default when you have the choice.

## The demo (the "Juice Shop" of this repo)

[`models/build_models.py`](../models/build_models.py) writes two artifacts:

- `artifacts/benign.pkl` — plain data, nothing executes on load.
- `artifacts/malicious.pkl` — a pickle whose `__reduce__` runs a shell command
  (a harmless `echo`) **when unpickled**.

The malicious one is never loaded — it exists only to be **caught by the
scanners**, exactly like the intentionally vulnerable target in project #1.

## The chain, mapped from images to models

The defensive chain is the same `build -> scan -> sign -> verify`, reusing the
**same cosign key** as the image pipeline:

| Step | Image (`.gitlab-ci.yml`) | Model (`Makefile`) |
|------|--------------------------|--------------------|
| Inventory / scan | `syft` SBOM | **`modelscan` + `picklescan`** — scan for unsafe code |
| Sign | `cosign sign` (image digest) | **`cosign sign-blob`** (file digest) |
| Verify | `cosign verify` / Kyverno at admission | **`cosign verify-blob`** before load |

```bash
make models   # build benign + malicious demo artifacts
make scan     # modelscan + picklescan -> malicious.pkl is flagged
make sign     # cosign sign-blob -> artifacts/benign.pkl.bundle
make verify   # cosign verify-blob -> proof it's ours, pre-load
```

### Why scan *and* sign?

They answer different questions, and you need both:

- **Signing** proves *provenance + integrity* — "this is the exact file we
  produced." It does **not** prove the file is safe; you can faithfully sign a
  malicious model.
- **Scanning** proves *safety* — "this file has no executable payload." It does
  **not** prove origin; a clean file could still be a swap from an attacker.

Sign what you scanned, verify before you load. That is the model-equivalent of
"only signed images run" from the image side of this repo.

## The "admission control" analogue

For images, **Kyverno verifyImages** is the gate: unsigned ⇒ never runs. For
models there is no cluster admission step — the equivalent is a **load-time
guard** in your serving/training code: `verify-blob` (and a scan) **before**
`pickle.load` / `torch.load`, and preferring `weights_only=True` / `safetensors`.
The principle is the same: verification has to happen at the moment of use, or
the signature is theatre.

## How this maps to the other projects

- **#3 (this repo)** now covers both artifact types: container images **and**
  model files, with one signing identity.
- **#6 mcp-security-toolkit** could expose `modelscan` as another MCP tool, so an
  agent can scan a model on demand — the same pattern as `trivy_fs_scan`.
- **#7 ai-security-lab** attacks the *runtime* of an AI system (prompt injection,
  tool poisoning); this protects the *artifact* it loads. Code gated (#2), image
  + model signed (#3), agent runtime hardened (#7).

## Going further

- **Keyless / OIDC** signing (Fulcio + Rekor) so models are signed by a CI
  identity with a transparency-log entry — more SLSA-aligned than a long-lived key.
- **SBOM for models** — emerging formats (e.g. AI/ML BOM) inventory training
  data, base model and license lineage, not just packages.
- **Provenance attestation** — `cosign attest` a statement about *how* the model
  was trained/produced, the same way the image SBOM is attested here.
