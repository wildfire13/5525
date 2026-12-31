"""Cases and result contract shared by the FHD runner and its parent."""
import json

SUITES = [
    'mock_character_migration', 'character_ab_fixes', 'character_details_parity',
    'mock_shop_migration', 'mock_facility_migration', 'mock_facility_presentation',
    'facility_readability_polish', 'background_ui_polish', 'shop_entry_position',
    'mock_travel_regression', 'mock_journey_integration', 'mock_service_regression',
    'mock_deployment_regression', 'combat_b_ui', 'battle_feedback_261116', 'battle_selection_regression',
    'menu_exit_regression', 'quest_reward_display_regression',
    'standalone_quest_failure_regression', 'quest_modal_regression',
    'npc_meeting_regression', 'town_meeting_layout_regression', 'quest_decisions_regression', 'quest_aftermath_access_regression',
]

# Normal push/PR checks follow player actions. Visual reviews can still run via --only.
CI_SUITES = [
    'guild_burial', 'mock_facility_migration', 'owned_equipment_regression', 'mock_shop_migration',
    'shop_drag_261119', 'inventory_context_regression', 'mock_service_regression', 'mock_journey_integration',
    'departure_inventory',
    'standalone_quest_failure_regression', 'quest_decisions_regression',
    'mock_deployment_regression', 'deployment_recovery_regression', 'battle_selection_regression', 'skill_effect_regression',
    'turn_order_keyboard_regression', 'window_grid_regression', 'menu_exit_regression',
    'result_record_r4', 'phase_a_ui_stability',
    'phase_b_ui_comparison', 'phase_b_emma_ui', 'phase_cde_ui', 'gate3b_tactics_ui', 'map_footer_regression', 'wave1_ui', 'wave2_ui', 'tutorial_header', 'wave3_ui', 'wave4_ui', 'balance_adoption_ui', 'ap_ui',
]

ERROR_KINDS = {"script-error", "engine-error", "assertion", "resource-leak", "timeout", "process-exit", "launch-error", "cleanup-error"}


def read_results(path, expected):
    try:
        rows = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return [], "missing-or-invalid-report"
    if not isinstance(rows, list):
        return [], "invalid-report"
    suites = []
    for index, row in enumerate(rows):
        if index >= len(expected) or not isinstance(row, dict) or row.get("name") != expected[index]:
            return suites, "unexpected-case"
        errors = row.get("errors")
        if (not isinstance(errors, list) or not all(isinstance(e, str) and e in ERROR_KINDS for e in errors)
                or type(row.get("exit")) is not int or type(row.get("passed")) is not bool
                or row["passed"] != (row["exit"] == 0 and not errors)):
            return suites, "invalid-case-result"
        suites.append({key: row[key] for key in ("name", "exit", "passed", "errors")})
    return suites, "" if len(suites) == len(expected) else "incomplete-report"
