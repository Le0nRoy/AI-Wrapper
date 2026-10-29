"""Offline contract checks for the Tortuga skill."""
from pathlib import Path
import unittest


SKILL_DIR = Path(__file__).resolve().parents[1]
SKILL = (SKILL_DIR / "SKILL.md").read_text()
WORKFLOW = (SKILL_DIR / "references" / "umbrella-workflow.md").read_text()
TEMPLATE = (SKILL_DIR / "templates" / "integration-acceptance.md").read_text()


class AcceptanceBoundaryTests(unittest.TestCase):
    def test_child_authorization_does_not_authorize_integration_merge(self):
        self.assertIn("does not authorize merging the integration PR", SKILL)
        self.assertIn("Child-merge authorization", WORKFLOW)

    def test_final_gate_requires_exact_merge_approval(self):
        self.assertIn("explicitly approves that exact merge", SKILL)
        self.assertIn("explicit approval to merge that exact integration PR", WORKFLOW)

    def test_ready_state_produces_acceptance_handoff(self):
        self.assertIn("templates/integration-acceptance.md", SKILL)
        self.assertIn("ready for acceptance testing, not yet authorized to merge", TEMPLATE)
        self.assertIn("Exact head", TEMPLATE)

    def test_integration_preflight_covers_metadata_and_verification(self):
        for requirement in (
            "PR title and body",
            "checklist state",
            "Local verification",
            "blocking finding",
            "owner-visible manual checks",
        ):
            self.assertIn(requirement, WORKFLOW)

    def test_deployment_requires_separate_permission(self):
        self.assertIn("Do not deploy unless explicitly requested", WORKFLOW)

    def test_runtime_edits_must_sync_to_committed_source(self):
        self.assertIn("evolving mirror, not a final release", SKILL)
        self.assertIn("under `~/.hermes`", SKILL)
        self.assertIn("Do not run `chezmoi apply`", SKILL)


if __name__ == "__main__":
    unittest.main()
