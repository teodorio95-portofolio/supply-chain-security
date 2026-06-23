# supply-chain-security

> Project **#3** of the DevSecOps portfolio: prove that **only images we built
> and signed** can run in the cluster. Build → SBOM → **sign (cosign)** → push →
> **verify at admission (Kyverno)**.

This is the supply-chain half of "shift everywhere". Project #2 gates the *code*;
this gates the *artifact* — defending against a tampered image, a compromised
registry, or a typosquatted base.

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

## Setup

1. **Keys** (already generated): `cosign/cosign.pub` is committed; `cosign.key`
   is git-ignored (the private key never goes in the repo).
2. **GitLab CI/CD variables** (Settings → CI/CD → Variables):
   - `COSIGN_PRIVATE_KEY` = the contents of `cosign/cosign.key`
   - `COSIGN_PASSWORD` = *(empty — the demo key has no password)*
   - Registry creds (`CI_REGISTRY*`) are injected by GitLab automatically.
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
├── .gitlab-ci.yml           # build -> sbom -> sign -> verify
├── app/                     # the tiny image we sign
│   ├── Dockerfile
│   └── index.html
├── cosign/
│   └── cosign.pub           # public key (private key is git-ignored / a CI var)
├── policies/
│   └── verify-images.yaml   # Kyverno verifyImages (scoped, Audit)
└── docs/
    └── supply-chain.md      # concepts: SBOM, signing, attestation, SLSA
```

## ⚠️ Note

The committed key is a **demo key with no password** — fine for a lab/portfolio,
not for production. In a real setup use a password-protected or KMS-backed key
(or keyless/OIDC), and rotate regularly.
