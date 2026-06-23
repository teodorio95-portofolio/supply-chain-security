# Concepts: SBOM, signing, attestation, SLSA

## The threat
You pull `nginx` — but is it really nginx? Did someone tamper with your image in
the registry? Did a build inject a backdoor? Supply-chain security answers
"**can I prove this exact artifact came from my pipeline, unaltered?**"

## SBOM (Software Bill of Materials)
A machine-readable list of everything inside an image — packages, versions,
licenses. Generated here with **syft** (SPDX format). Uses:
- Vulnerability triage: when a new CVE drops, grep your SBOMs to see what's affected.
- Provenance & compliance: an inventory of what you ship.

## Signing (cosign)
**cosign** (part of Sigstore) creates a cryptographic **signature** over the
image **digest** and stores it in the registry next to the image. Anyone with the
**public key** can verify it; only the **private key** holder can produce it.

- **Key-based** (used here): a keypair you manage. Simple, reproducible.
- **Keyless** (OIDC/Fulcio): no long-lived keys — you sign as an identity (e.g.
  the CI job), backed by short-lived certs and a transparency log. More SLSA-aligned.

Always sign by **digest** (`@sha256:...`), never a mutable tag — a tag can be
re-pointed at a different image.

## Attestation
A **signed statement about** an artifact — e.g. "here is the SBOM for this
digest", "here is the build provenance". `cosign attest` attaches the SBOM as a
signed attestation, so the inventory itself is tamper-evident.

## Admission enforcement (Kyverno verifyImages)
Signing is useless if nothing checks it. **Kyverno verifyImages** verifies the
signature **at admission time** — when a pod is created — and blocks images that
aren't signed by a trusted key. This is the gate that makes the whole chain
meaningful: unsigned ⇒ never runs.

## SLSA (Supply-chain Levels for Software Artifacts)
A framework grading how trustworthy your build/provenance is (L1→L3+). Signing +
SBOM + attestations + a hardened, auditable pipeline move you up the levels. This
project demonstrates the building blocks; keyless signing + provenance
attestation would push it further.

## How this maps to the other projects
- **#1 secure-k8s-lab** runs Kyverno — the policy here is applied there.
- **#2 devsecops-pipeline** gates the *code*; this gates the *artifact*.
- Together: code scanned, image signed, only verified artifacts admitted.
