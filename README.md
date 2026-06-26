# supply-chain-security

> Project **#3** of the DevSecOps portfolio: prove that **only images we built
> and signed** can run in the cluster. Build → SBOM → **sign (cosign)** → push →
> **verify at admission (Kyverno)**. The same chain is extended to **AI models**.

This is the supply-chain half of "shift everywhere". Project #2 gates the *code*;
this gates the *artifact* — defending against a tampered image, a compromised
registry, or a typosquatted base — and now also a malicious **model** file.

## The chain

```mermaid
flowchart LR
    B[build image] --> S[SBOM<br/>syft]
    S --> G[sign + attest<br/>cosign key]
    G --> P[(GitLab<br/>registry)]
    P --> K{Kyverno<br/>verifyImages}
    K -->|signed by our key| OK[admitted ✓]
    K -->|unsigned / wrong key| NO[blocked ✗]
```

| Step | Tool | What it produces |
|------|------|------------------|
| Build | Docker | the image (`app/`) |
| SBOM | **syft** | `sbom.spdx.json` — the bill of materials |
| Sign + attest | **cosign** | a signature + a signed SBOM attestation in the registry |
| Verify | **cosign** / **Kyverno** | proof the image is ours, enforced at admission |

## Will this block images I didn't build? **No.**

The Kyverno policy ([policies/verify-images.yaml](policies/verify-images.yaml))
is **scoped** via `imageReferences` to our registry only:

```yaml
imageReferences:
  - "registry.gitlab.com/teodorio95/supply-chain-security*"
```

So our images must be signed by our key, while `juice-shop`, `nginx`, `kyverno`,
`argocd` and any other upstream image are **unaffected**. You can later add
entries to verify trusted third parties by *their* keys, or allowlist specific
images — it's opt-in per pattern, never all-or-nothing.

## Extending the chain to AI models

A model you download (Hugging Face, an MLflow registry, a teammate's `.pkl`) is
**just another artifact** — and a more dangerous one: many model formats embed
**arbitrary code that runs the moment you load them**. A pickle with a malicious
`__reduce__` executes on `pickle.load()`; the same applies to `torch.load`, Keras
`.h5` Lambda layers, and more. So the supply-chain question is identical: *can I
prove this exact model came from a trusted source, unaltered and free of
executable payloads, before I load it?*

This repo answers it by reusing the **same chain** — build → scan → sign → verify
— for models, with the same cosign key, runnable **locally and offline** via the
`Makefile`:

```bash
make models   # build a benign + a deliberately MALICIOUS demo artifact
make scan     # modelscan + picklescan -> flags the malicious pickle
make sign     # cosign sign-blob (by digest) -> artifacts/benign.pkl.bundle
make verify   # cosign verify-blob -> proof the model is ours, before loading
```

| Step | Image (existing) | Model (new) |
|------|------------------|-------------|
| Inventory / scan | syft SBOM | **modelscan + picklescan** (unsafe-code scan) |
| Sign | `cosign sign` (image digest) | **`cosign sign-blob`** (file digest) |
| Verify | `cosign verify` / Kyverno admission | **`cosign verify-blob`** before load |

The deliberately malicious artifact ([models/build_models.py](models/build_models.py))
is the Juice Shop of this repo: it exists **only to be caught by the scanners**
and is never loaded. See [docs/ai-supply-chain.md](docs/ai-supply-chain.md) for
the threat model and how this maps to projects #6 (mcp-security-toolkit) and #7
(ai-security-lab).

## Setup

1. **Keys** (already generated): `cosign/cosign.pub` is committed; `cosign.key`
   is git-ignored (the private key never goes in the repo).
2. **GitLab CI/CD variables** (Settings → CI/CD → Variables):
   - `COSIGN_PRIVATE_KEY` = **base64** of `cosign/cosign.key` on a single line
     (GitLab can't *mask* multi-line values, so we base64 it and decode in the
     job). Produce + copy it with:
     ```bash
     base64 -i cosign/cosign.key | tr -d '\n' | pbcopy
     ```
   - `COSIGN_PASSWORD` = *(empty — the demo key has no password)*
   - Registry creds (`CI_REGISTRY*`) are injected by GitLab automatically.

   > Prefer not to base64? Use a **File**-type variable holding the raw key
   > instead, and change the job to `cosign sign --key "$COSIGN_PRIVATE_KEY"`
   > (File-type vars can't be masked, only protected).
3. Push → the pipeline builds, SBOMs, signs and verifies the image.

> Regenerate keys anytime with `cosign generate-key-pair` (run with
> `COSIGN_PASSWORD=""` for the demo). Update `cosign.pub` here **and** in the
> Kyverno policy, and `COSIGN_PRIVATE_KEY` in CI.

## Enforce it in the cluster (project #1)

Apply the policy to the lab cluster (Kyverno is already running there):

```bash
kubectl apply -f policies/verify-images.yaml
kubectl get clusterpolicy verify-image-signatures
```

It ships in **Audit** (reports only). Once you've confirmed your signed image
passes and an unsigned one is flagged, flip `failureAction: Enforce` to actually
block unsigned images — the same Audit→Enforce discipline as project #1.

## Demo (signed vs unsigned)

```bash
# our signed image -> admitted
kubectl run signed --image=registry.gitlab.com/teodorio95/supply-chain-security/demo:<tag>

# an unsigned image from our registry -> flagged (Audit) / blocked (Enforce)
kubectl run unsigned --image=registry.gitlab.com/teodorio95/supply-chain-security/demo:unsigned

# an upstream image -> always allowed (out of scope)
kubectl run upstream --image=nginx
```

## Layout

```
supply-chain-security/
├── Makefile                  # local model demo: build -> scan -> sign -> verify
├── .gitlab-ci.yml            # image pipeline: build -> sbom -> sign -> verify
├── app/                      # the tiny image we sign
│   ├── Dockerfile
│   └── index.html
├── models/                   # AI model supply-chain demo (free, offline)
│   ├── build_models.py       # benign + deliberately-malicious demo artifacts
│   └── requirements.txt      # modelscan + picklescan
├── cosign/
│   └── cosign.pub            # public key (private key is git-ignored / a CI var)
├── policies/
│   └── verify-images.yaml    # Kyverno verifyImages (scoped, Audit)
└── docs/
    ├── supply-chain.md       # concepts: SBOM, signing, attestation, SLSA
    └── ai-supply-chain.md    # the same chain, applied to AI models
```

## ⚠️ Note

The committed key is a **demo key with no password** — fine for a lab/portfolio,
not for production. In a real setup use a password-protected or KMS-backed key
(or keyless/OIDC), and rotate regularly. The malicious model artifact is built
locally for scanning only — **never `pickle.load()` an untrusted model**.
