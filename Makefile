APP_DIR := apps/aerove-concord

.PHONY: help check analyze test package-android

help:
	@echo 'make check            # validate workspace layout and document links'
	@echo 'make analyze          # analyze AEROVE'
	@echo 'make test             # test AEROVE'
	@echo 'make package-android  # package the AEROVE Android APKs'

check:
	python tooling/workspace.py check

analyze test package-android:
	$(MAKE) -C $(APP_DIR) $@
