"""Phase 1 structural and configuration sanity tests (Python stdlib only)."""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parent.parent


class Phase1SetupTest(unittest.TestCase):
    def test_required_directories_exist(self) -> None:
        expected_dirs = [
            "apps/client_flutter/lib/app",
            "apps/client_flutter/lib/core",
            "apps/client_flutter/lib/features/home",
            "apps/client_flutter/lib/features/send",
            "apps/client_flutter/lib/features/receive",
            "apps/client_flutter/lib/features/nearby",
            "apps/client_flutter/lib/features/cloud_transfer",
            "apps/client_flutter/lib/features/qr_share",
            "apps/client_flutter/lib/features/transfer_progress",
            "apps/client_flutter/lib/features/history",
            "apps/client_flutter/lib/features/devices",
            "apps/client_flutter/lib/features/settings",
            "services/api/app/api",
            "services/api/app/core",
            "services/api/app/db",
            "services/api/app/models",
            "services/api/app/schemas",
            "services/api/app/services",
            "services/api/tests",
            "infra/docker",
            "infra/deployment",
            "infra/nginx",
            "docs/decisions",
        ]
        for rel in expected_dirs:
            self.assertTrue((ROOT / rel).is_dir(), f"Missing directory: {rel}")

    def test_required_docs_and_configs_exist(self) -> None:
        expected_files = [
            "README.md",
            ".gitignore",
            ".env.example",
            "docker-compose.yml",
            "docs/architecture.md",
            "docs/api.md",
            "docs/threat-model.md",
            "docs/roadmap-checklist.md",
            "docs/decisions/0001-cloud-first-and-stack.md",
            "scripts/check_env.sh",
        ]
        for rel in expected_files:
            self.assertTrue((ROOT / rel).is_file(), f"Missing file: {rel}")

    def test_env_example_has_no_real_secrets_and_has_required_keys(self) -> None:
        content = (ROOT / ".env.example").read_text(encoding="utf-8")
        for key in (
            "SECRET_KEY=",
            "TOKEN_PEPPER=",
            "DATABASE_URL=",
            "S3_ENDPOINT_URL=",
            "S3_BUCKET_NAME=",
            "MINIO_ROOT_USER=",
            "MINIO_ROOT_PASSWORD=",
        ):
            self.assertIn(key, content)
        self.assertIn("CHANGE_ME", content)


if __name__ == "__main__":
    unittest.main()
