.PHONY: check deploy verify connect destroy fmt
check:   ; scripts/00-check-prereqs.sh
deploy:  ; scripts/01-deploy.sh
verify:  ; scripts/02-verify.sh
connect: ; scripts/03-connect.sh
destroy: ; scripts/99-destroy.sh
fmt:     ; terraform -chdir=terraform fmt -recursive
