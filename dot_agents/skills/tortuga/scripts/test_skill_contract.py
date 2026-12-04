"""Offline contract checks for the Tortuga skill."""
from pathlib import Path
import unittest


SKILL_DIR = Path(__file__).resolve().parents[1]
SKILL = (SKILL_DIR / "SKILL.md").read_text()
WORKFLOW = (SKILL_DIR / "references" / "umbrella-workflow.md").read_text()
TEMPLATE = (SKILL_DIR / "templates" / "integration-acceptance.md").read_text()


class AcceptanceBoundaryTests(unittest.TestCase):
    def test_child_authorization_does_not_authorize_final_integration_merge(self):
        self.assertIn("does not authorize merging the final integration PR", SKILL)
        self.assertIn("Child-merge authorization", WORKFLOW)

    def test_final_gate_requires_exact_merge_approval(self):
        self.assertIn("explicitly approves that exact merge", SKILL)
        self.assertIn("explicit approval to merge that exact integration PR", WORKFLOW)

    def test_final_acceptance_scoped_to_default_branch_target(self):
        self.assertIn(
            "Reserve final acceptance for the integration PR targeting the default branch",
            SKILL,
        )
        self.assertIn("applies only to that final integration PR, not to every integration PR", SKILL)
        self.assertIn("apply only to the integration PR targeting the default branch", WORKFLOW)
        self.assertIn("not a separate gate for nested integration PRs", TEMPLATE)
        self.assertIn(
            "Classify integration merge gates by the PR's actual base and the owner's authorized scope",
            SKILL,
        )
        self.assertNotIn("Treat the final integration PR as a separate acceptance gate", SKILL)

    def test_final_handoff_stops_with_evidence_and_uses_template_as_format(self):
        self.assertIn(
            "stop and give the user the PR URL, exact head, verification results, unresolved risks",
            WORKFLOW,
        )
        self.assertIn("templates/integration-acceptance.md", SKILL)
        self.assertIn("only as the format of the stop-and-handoff", SKILL)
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


class DecompositionTests(unittest.TestCase):
    def test_decompose_requires_explicit_approval(self):
        self.assertIn("ask for explicit approval before adding `agent:decompose`", SKILL)
        self.assertIn(
            "Ask for explicit approval to add `agent:decompose`; completing the umbrella "
            "does not imply permission to create Issues",
            WORKFLOW,
        )

    def test_batch_authorization_does_not_auto_decompose(self):
        for text in (SKILL, WORKFLOW):
            self.assertNotIn("covers completing the umbrella, add `agent:decompose`", text)

    def test_needs_decomposition_blocks_implementation(self):
        self.assertIn("If research returns `SCOPE: NEEDS_DECOMPOSITION`, do not add `agent:implement`", SKILL)


class RuntimeInstructionTests(unittest.TestCase):
    def test_milestone_umbrella_precedes_dispatch(self):
        self.assertIn("Establish a milestone umbrella", SKILL)
        self.assertIn("before dispatching any Tortuga job", SKILL)

    def test_loop_meta_scoped_to_review_commit(self):
        self.assertIn("Scope every `AGENT_LOOP_META` result to the review's commit SHA", SKILL)

    def test_ci_rerun_auth_failure_refreshes_credentials(self):
        self.assertIn("For an authorized CI rerun that fails authentication or authorization", SKILL)
        self.assertIn("retry once", SKILL)

    def test_provider_quota_wait_is_not_an_approval_gate(self):
        self.assertIn("On provider quota exhaustion, preserve work and keep monitoring", SKILL)

    def test_batch_cursor_and_run_id_sorting(self):
        self.assertIn("compact batch cursor", SKILL)
        self.assertIn("sort by `created_at` and track the intended run ID", WORKFLOW)

    def test_contract_matrix_fields(self):
        for field in ("contract matrix", "allowed reads/writes", "required prevention boundary", "retained user action"):
            self.assertIn(field, WORKFLOW)

    def test_final_readback_requires_latest_head_ci_and_review(self):
        self.assertIn("read back the remote branch/head and verify", WORKFLOW)


class OpsSessionContractTests(unittest.TestCase):
    def test_session_roles_split_ops_from_main(self):
        self.assertIn("## Session roles", SKILL)
        self.assertIn("<repo>/.ops/RUNBOOK.md", SKILL)
        self.assertIn("never runs Monitor loops for stack operations", SKILL)

    def test_host_values_are_overridable_defaults(self):
        self.assertIn("### Host-dependent values", SKILL)
        self.assertIn("<repo>/.ops/host-profile.yaml", SKILL)
        self.assertIn("the operator's approval", SKILL)
        self.assertIn("`max_dind_containers: 1` unless host swap is configured", SKILL)

    def test_reply_contract_and_sweep(self):
        self.assertIn("### Reply contract and status template", SKILL)
        self.assertIn("### Orchestrator sweep", SKILL)
        self.assertIn("`sweep_interval` (default 30 min; host-overridable", SKILL)

    def test_base_branch_check_before_restore(self):
        self.assertIn("Content the PR itself added is not a \"restoration\"", SKILL)

    def test_chained_authorization_covers_children_not_final_pr(self):
        self.assertIn("Chained authorization", SKILL)
        self.assertIn("or the final PR targeting the default branch", SKILL)

    def test_sub_pr_merge_recipe(self):
        self.assertIn("### Sub-PR merge recipe", WORKFLOW)
        self.assertIn("If the merge failed, close nothing", WORKFLOW)
        self.assertIn("--match-head-commit", WORKFLOW)
        self.assertIn("Never merge umbrella PRs into the default branch", SKILL)


if __name__ == "__main__":
    unittest.main()
