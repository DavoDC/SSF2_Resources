# Tests

Developer tests for `scripts/INSTALL_SSF2.sh` and the Player Guide sync. Not intended for end users.

Run from any directory:
```bash
bash tests/test_download_fallback.sh
bash tests/test_dry_run.sh
bash tests/test_ansi_log.sh
bash tests/test_empty_url_guard.sh
bash tests/test_quoted_paths.sh
bash tests/test_cd_guards.sh
bash tests/test_repo_refs.sh
bash tests/test_download_name.sh
bash tests/test_download_guards.sh
bash tests/test_pkg_map.sh
bash tests/test_strict_mode.sh
bash tests/test_error_paths.sh
bash tests/test_trust_location.sh
bash tests/test_url_precheck.sh
bash tests/test_guide_sync.sh
```

Tests use mocked `wget`/`curl` - no network calls, no downloads.
test_strict_mode.sh also runs shellcheck when it is installed (or set SHELLCHECK to its path); CI always runs it.
