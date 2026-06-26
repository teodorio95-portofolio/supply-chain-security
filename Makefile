# Local AI-model supply-chain demo: build -> scan -> sign -> verify.
# Free, offline, no GitLab needed. The image pipeline lives in .gitlab-ci.yml.
#
#   make            # show this help
#   make scan       # build the demo artifacts and scan them for unsafe code
#
# Signing needs the private key locally (cosign/cosign.key is git-ignored).
# Regenerate a demo key with:  cosign generate-key-pair   (COSIGN_PASSWORD="")

.DEFAULT_GOAL := help
.PHONY: help models scan sign verify clean

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-10s\033[0m %s\n", $$1, $$2}'

models: ## Build the benign + deliberately-malicious demo artifacts
	python models/build_models.py

scan: models ## Scan the artifacts for unsafe code (modelscan + picklescan)
	@echo "==> modelscan (expect: benign clean, malicious FLAGGED)"
	-modelscan -p artifacts/benign.pkl
	-modelscan -p artifacts/malicious.pkl
	@echo "==> picklescan"
	-picklescan -p artifacts

sign: ## Sign the benign artifact by its digest (cosign sign-blob, key-based)
	cosign sign-blob --key cosign/cosign.key --yes \
		--bundle artifacts/benign.pkl.bundle artifacts/benign.pkl

verify: ## Verify the benign artifact's signature before loading it
	cosign verify-blob --key cosign/cosign.pub \
		--bundle artifacts/benign.pkl.bundle artifacts/benign.pkl

clean: ## Remove generated artifacts
	rm -rf artifacts
