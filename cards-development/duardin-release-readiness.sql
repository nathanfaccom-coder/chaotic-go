-- Read-only compatibility report for a native database before installing Duardin.
-- The expected fingerprints come from the original-function guards in the release.
begin read only;
set local search_path = pg_catalog, public, pg_temp;

with native_functions(signature, expected) as (
 values
  ('public.chaotic_apply_preview_3x3_training_acid_101(uuid,integer)', '74620d95afc8598583863b42d208fd7d'),
  ('public.chaotic_apply_preview_3x3_training_attack_lock(uuid,integer)', '1a7720b5a7a1d7ec790aa06a30d6ba4f'),
  ('public.chaotic_apply_preview_3x3_training_base_105(uuid,integer)', '6edf1778104ce00d6d9804d38f8f8e5a'),
  ('public.chaotic_apply_preview_3x3_training_fallen_allies(uuid,integer)', 'a92d54d7b22326d18096813414b03cb7'),
  ('public.chaotic_apply_preview_3x3_training_fire_104(uuid,integer)', 'f05fe2915cf93412c933c4218bf165a9'),
  ('public.chaotic_apply_preview_3x3_training_sonar_110(uuid,integer)', '18583a7b5d5166f55d34423d9d57a291'),
  ('public.chaotic_apply_preview_3x3_training_sopro_115(uuid,integer)', 'f75a07c8b0690d7e0771b9d0ed71c77b'),
  ('public.chaotic_apply_preview_3x3_training_speed_108(uuid,integer)', '99bb0f3abe36c79b75ce3210e2860ef7'),
  ('public.chaotic_apply_preview_3x3_training_tornado_109(uuid,integer)', '0d374683dbf4db2a7e5d7690b70ac715'),
  ('public.chaotic_apply_preview_3x3_training_vine_107(uuid,integer)', '8d2dd4a208dc1ab0070234b760efe618'),
  ('public.chaotic_apply_preview_hp_projection(uuid,integer)', '094bf0b071af764eeee4c54b5770056d'),
  ('public.chaotic_get_preview_3x3_borrowed_105_priority(uuid)', '54b58141301fbef4d8cc366a5582a3a3'),
  ('public.chaotic_get_preview_3x3_borrowed_attacks(uuid)', 'cfcab12e98bfcb1a3ca61adcd6d7051d'),
  ('public.chaotic_get_preview_3x3_resume_status(uuid)', 'b0c766d591871f3fb2397750ba4b73ad'),
  ('public.chaotic_guard_borrowed_105_optional_reveal_turn()', '00363c0f3c6dd71e98f48953579c4b2e'),
  ('public.chaotic_guard_preview_3x3_poison_source()', '47d6dcbb5aeece6f9f5fc46ed6357453'),
  ('public.chaotic_inspect_preview_3x3_poison_crystal_206(uuid,integer)', 'e0bfc76dc4772c6cda3a3f252e81169d'),
  ('public.chaotic_pass_turn(uuid,integer)', '5df29c8b79cbea55ebeb761cb411e0fb'),
  ('public.chaotic_record_preview_3x3_training_knockout()', 'e299e8de8ee8457183da7b0f0a941bfa'),
  ('public.chaotic_resolve_preview_3x3_borrowed_105_reveal(uuid,integer,integer,boolean)', 'abf917ea512fdd8c37e7bf316ee9866b'),
  ('public.chaotic_resolve_preview_3x3_sonar_search(uuid,integer,integer,boolean)', 'c923274a1fc2a04103f059f554a68e2c'),
  ('public.chaotic_resolve_preview_3x3_vento_reveal(uuid,integer,integer,boolean)', '92e5888e38cf3b6c39e27b2d1ed1a9ac'),
  ('public.chaotic_restore_3x3_loans_before_training_outcome()', '73b8d6f91b0cf8af2c89b526b9e4ec4d'),
  ('public.chaotic_settle_preview_3x3_borrowed_105_base(uuid,integer)', 'f3f95b16a886bf0c3f02c70ff04a0a43'),
  ('public.chaotic_spend_preview_3x3_attack(uuid,integer)', 'd91c9ae476033d6e1922eea0cc88dd90'),
  ('public.chaotic_validate_3x3_training_outcome_source()', '990771d8309df9dee1adb368c927dbce')
), native_relations(name) as (
 values ('auth.users'), ('public.chaotic_game_nodes'), ('public.chaotic_preview_card_reference'),
 ('public.chaotic_preview_mugic_token_catalog'), ('public.chaotic_preview_loadouts'),
 ('public.chaotic_preview_3x3_hp_wallets'), ('public.chaotic_preview_3x3_training_outcomes'),
 ('public.chaotic_preview_3x3_training_damage_events'), ('public.chaotic_preview_3x3_borrowed_105_base_events'),
 ('public.chaotic_preview_3x3_contact_intents'), ('public.chaotic_preview_burst_order_plans'),
 ('public.chaotic_match_turns')
), native_entry_points(signature) as (
 values ('auth.uid()'), ('public.chaotic_open_preview_3x3_contact(uuid,integer,integer,integer)'),
 ('public.chaotic_get_preview_3x3_safe_state(uuid)'), ('public.chaotic_get_preview_3x3_safe_inspections(uuid)'),
 ('public.chaotic_pass_turn(uuid,integer)'), ('public.chaotic_apply_preview_hp_projection(uuid,integer)'),
 ('public.chaotic_apply_preview_3x3_training_base_105(uuid,integer)'),
 ('public.chaotic_pass_preview_3x3_defense(uuid,integer)'),
 ('public.chaotic_prepare_preview_3x3_allies(uuid,integer,integer)')
), native_triggers(table_name, trigger_name, expected) as (
 -- Trigger functions can remain intact while their table bindings are missing or disabled.
 values
  ('public.chaotic_match_turns', 'chaotic_guard_borrowed_105_reveal_before_next_turn', '14a0d9929f93f4227b9db19e5f35bb70'),
  ('public.chaotic_preview_3x3_hp_wallets', 'chaotic_preview_3x3_training_knockout_after_hp', '0669b326b09faa7e94b0b32298eccc15'),
  ('public.chaotic_preview_3x3_poison_statuses', 'chaotic_preview_3x3_poison_source_required', 'f9c725c9b8a4599ed35873577aafe545'),
  ('public.chaotic_preview_3x3_training_outcomes', 'chaotic_archive_verified_training_result_after_insert', 'bf2e8cb4565cc1472e6ab5c252c901cb'),
  ('public.chaotic_preview_3x3_training_outcomes', 'chaotic_audit_3x3_training_outcome_source', '14b3c0f80f6c440e777aba0eec3b4d89'),
  ('public.chaotic_preview_3x3_training_outcomes', 'chaotic_restore_3x3_loans_before_training_outcome', '8e9131bf3e28165f1b6deeb46d1c613d')
), installation_triggers(table_name, trigger_name) as (
 -- New triggers on existing tables. New tables are checked in installation_markers.
 values
  ('public.chaotic_game_nodes', 'protect_claimed_duardin_album'),
  ('public.chaotic_match_turns', 'chaotic_guard_duardin_1x1_pending_turn'),
  ('public.chaotic_preview_3x3_borrowed_105_plans', 'chaotic_guard_duardin_borrowed_defense_choice'),
  ('public.chaotic_preview_3x3_defense_windows', 'chaotic_guard_duardin_104_choice'),
  ('public.chaotic_preview_3x3_defense_windows', 'chaotic_guard_duardin_105_defense_choice'),
  ('public.chaotic_preview_3x3_defense_windows', 'chaotic_guard_duardin_owned_defense_choice'),
  ('public.chaotic_preview_3x3_hp_wallets', 'chaotic_capture_duardin_3x3_identity'),
  ('public.chaotic_preview_hp_events', 'chaotic_record_preview_1x1_viper'),
  ('public.chaotic_preview_loadouts', 'chaotic_capture_duardin_1x1_identity'),
  ('public.chaotic_preview_mugic_token_wallets', 'chaotic_guard_duardin_1x1_reflection_tokens')
), installation_markers(name) as (
 -- Tables and explicitly named indexes created by the release bundle.
 values
  ('chaotic_internal.duardin_101_intents'),
  ('chaotic_internal.duardin_101_reflections'),
  ('chaotic_internal.duardin_104_intents'),
  ('chaotic_internal.duardin_104_reflections'),
  ('chaotic_internal.duardin_105_declines'),
  ('chaotic_internal.duardin_105_intents'),
  ('chaotic_internal.duardin_105_reflections'),
  ('chaotic_internal.duardin_106_poison_ticks'),
  ('chaotic_internal.duardin_106_poison_turns'),
  ('chaotic_internal.duardin_107_intents'),
  ('chaotic_internal.duardin_107_reflections'),
  ('chaotic_internal.duardin_110_intents'),
  ('chaotic_internal.duardin_110_reflections'),
  ('chaotic_internal.duardin_1x1_bomb_205_events'),
  ('chaotic_internal.duardin_1x1_identity'),
  ('chaotic_internal.duardin_1x1_outcomes'),
  ('chaotic_internal.duardin_1x1_reflections'),
  ('chaotic_internal.duardin_1x1_viper_ticks'),
  ('chaotic_internal.duardin_3x3_bomb_205_pending'),
  ('chaotic_internal.duardin_3x3_bomb_205_reflected_origins'),
  ('chaotic_internal.duardin_3x3_bomb_205_reservations'),
  ('chaotic_internal.duardin_3x3_bomb_205_reveals'),
  ('chaotic_internal.duardin_3x3_bomb_205_single_open_blast'),
  ('chaotic_internal.duardin_3x3_identity'),
  ('chaotic_internal.duardin_attack_lock_intents'),
  ('chaotic_internal.duardin_attack_lock_reflections'),
  ('chaotic_internal.duardin_borrowed_105_reactions'),
  ('chaotic_internal.duardin_borrowed_105_receipts'),
  ('chaotic_internal.duardin_capture_control'),
  ('chaotic_internal.duardin_capture_receipts'),
  ('chaotic_internal.duardin_claimed_capture_owner'),
  ('chaotic_internal.duardin_combat_legacy_copies'),
  ('chaotic_internal.duardin_fallen_allies_intents'),
  ('chaotic_internal.duardin_fallen_allies_reflections'),
  ('chaotic_internal.duardin_scanner_encounters'),
  ('chaotic_internal.duardin_scanner_presses'),
  ('public.chaotic_preview_1x1_viper_statuses'),
  ('public.chaotic_preview_duardin_1x1_reactions')
), installation_functions(signature) as (
 -- Functions introduced by the release, including overloaded signatures.
 values
  ('chaotic_internal.activate_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,integer,text)'),
  ('chaotic_internal.apply_duardin_borrowed_105_reaction(public.chaotic_preview_3x3_borrowed_105_plans,public.chaotic_preview_3x3_temporary_card_custody,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets)'),
  ('chaotic_internal.assert_duardin_101_reservation(chaotic_internal.duardin_101_intents,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,text,integer)'),
  ('chaotic_internal.assert_duardin_104_intent(chaotic_internal.duardin_104_intents,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,text)'),
  ('chaotic_internal.assert_duardin_107_reservation(chaotic_internal.duardin_107_intents,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,text,integer)'),
  ('chaotic_internal.assert_duardin_110_reservation(chaotic_internal.duardin_110_intents,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,text,integer)'),
  ('chaotic_internal.assert_duardin_3x3_champion(public.chaotic_preview_3x3_hp_wallets)'),
  ('chaotic_internal.assert_duardin_3x3_combatants(integer,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets)'),
  ('chaotic_internal.assert_duardin_attack_lock_reservation(chaotic_internal.duardin_attack_lock_intents,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,text,text)'),
  ('chaotic_internal.assert_duardin_borrowed_105_combatants(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets)'),
  ('chaotic_internal.assert_duardin_combat_provenance(uuid,text,jsonb)'),
  ('chaotic_internal.assert_duardin_fallen_allies_reservation(chaotic_internal.duardin_fallen_allies_intents,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,text,text,integer)'),
  ('chaotic_internal.borrowed_105_bomb_finished(public.chaotic_match_turns)'),
  ('chaotic_internal.capture_duardin_1x1_identity()'),
  ('chaotic_internal.capture_duardin_3x3_identity()'),
  ('chaotic_internal.chaotic_begin_duardin_scanner(uuid,boolean)'),
  ('chaotic_internal.check_duardin_identity_provenance()'),
  ('chaotic_internal.describe_duardin_1x1_bomb_205(chaotic_internal.duardin_1x1_bomb_205_events)'),
  ('chaotic_internal.describe_duardin_3x3_bomb_205(chaotic_internal.duardin_3x3_bomb_205_pending,uuid)'),
  ('chaotic_internal.describe_duardin_capture(chaotic_internal.duardin_capture_receipts,timestamp with time zone)'),
  ('chaotic_internal.duardin_101_attack_context(uuid,integer,boolean)'),
  ('chaotic_internal.duardin_101_knockout_matches(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_defense_windows)'),
  ('chaotic_internal.duardin_104_attack_context(uuid,integer,boolean)'),
  ('chaotic_internal.duardin_104_knockout_matches(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_defense_windows)'),
  ('chaotic_internal.duardin_105_context(uuid,integer)'),
  ('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb)'),
  ('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb,boolean)'),
  ('chaotic_internal.duardin_106_tick_knockout(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets)'),
  ('chaotic_internal.duardin_106_tick_outcome(public.chaotic_preview_3x3_training_outcomes)'),
  ('chaotic_internal.duardin_106_tick_protector(uuid,uuid,integer)'),
  ('chaotic_internal.duardin_106_tick_targets(uuid,uuid,integer)'),
  ('chaotic_internal.duardin_107_attack_context(uuid,integer,boolean)'),
  ('chaotic_internal.duardin_107_has_attack_lock(public.chaotic_preview_3x3_training_damage_events)'),
  ('chaotic_internal.duardin_107_knockout_matches(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_defense_windows)'),
  ('chaotic_internal.duardin_110_attack_context(uuid,integer,boolean)'),
  ('chaotic_internal.duardin_110_knockout_matches(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_defense_windows)'),
  ('chaotic_internal.duardin_1x1_viper_target(public.chaotic_match_turns)'),
  ('chaotic_internal.duardin_1x1_wallet(public.chaotic_preview_hp_wallets)'),
  ('chaotic_internal.duardin_3x3_bomb_205_knockout(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets)'),
  ('chaotic_internal.duardin_3x3_bomb_205_original_in_album(uuid,text)'),
  ('chaotic_internal.duardin_3x3_bomb_205_outcome(public.chaotic_preview_3x3_training_outcomes)'),
  ('chaotic_internal.duardin_3x3_bomb_205_verified(public.chaotic_preview_3x3_private_equipment_checks,public.chaotic_preview_3x3_defense_windows,text)'),
  ('chaotic_internal.duardin_3x3_defeated_teams(uuid)'),
  ('chaotic_internal.duardin_3x3_formation(uuid,uuid)'),
  ('chaotic_internal.duardin_3x3_protector(public.chaotic_preview_3x3_hp_wallets,integer)'),
  ('chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(public.chaotic_preview_3x3_hp_wallets,integer,text)'),
  ('chaotic_internal.duardin_album_entries(jsonb)'),
  ('chaotic_internal.duardin_attack_lock_attack_context(uuid,integer,boolean)'),
  ('chaotic_internal.duardin_attack_lock_has_effect(public.chaotic_preview_3x3_training_damage_events)'),
  ('chaotic_internal.duardin_attack_lock_knockout_matches(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_defense_windows)'),
  ('chaotic_internal.duardin_borrowed_105_choice(uuid,integer,text,boolean)'),
  ('chaotic_internal.duardin_fallen_allies_context(uuid,integer,boolean)'),
  ('chaotic_internal.duardin_fallen_allies_count_matches(public.chaotic_preview_3x3_training_damage_events,boolean)'),
  ('chaotic_internal.duardin_fallen_allies_knockout_matches(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_defense_windows)'),
  ('chaotic_internal.duardin_owned_defense_response(uuid,integer,text,text)'),
  ('chaotic_internal.guard_duardin_104_choice()'),
  ('chaotic_internal.guard_duardin_105_defense_choice()'),
  ('chaotic_internal.guard_duardin_1x1_pending_turn()'),
  ('chaotic_internal.guard_duardin_1x1_reflection_tokens()'),
  ('chaotic_internal.guard_duardin_borrowed_defense_choice()'),
  ('chaotic_internal.guard_duardin_owned_defense_choice()'),
  ('chaotic_internal.issue_duardin_capture(uuid,uuid,timestamp with time zone)'),
  ('chaotic_internal.lock_duardin_capture_admission()'),
  ('chaotic_internal.normalize_duardin_combat_dna(jsonb)'),
  ('chaotic_internal.open_duardin_1x1_bomb_205(public.chaotic_match_turns,text)'),
  ('chaotic_internal.open_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'),
  ('chaotic_internal.open_duardin_3x3_borrowed_105_bomb(public.chaotic_preview_3x3_hp_wallets,uuid,integer,text)'),
  ('chaotic_internal.open_duardin_3x3_vento_bomb(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'),
  ('chaotic_internal.open_next_duardin_3x3_borrowed_reflected_bomb(public.chaotic_match_turns,uuid)'),
  ('chaotic_internal.open_next_duardin_3x3_poison_bomb_205(public.chaotic_match_turns)'),
  ('chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(public.chaotic_match_turns)'),
  ('chaotic_internal.plan_duardin_reaction(integer,integer,integer,integer,text,boolean,boolean,boolean,boolean,boolean,boolean,boolean,text)'),
  ('chaotic_internal.preview_duardin_3x3_bomb_205_reservation(public.chaotic_match_turns,uuid)'),
  ('chaotic_internal.protect_claimed_duardin_album()'),
  ('chaotic_internal.record_duardin_3x3_borrowed_reflected_bomb(public.chaotic_match_turns,public.chaotic_preview_3x3_hp_wallets,uuid)'),
  ('chaotic_internal.record_preview_1x1_viper()'),
  ('chaotic_internal.settle_duardin_105(uuid,integer,integer)'),
  ('chaotic_internal.settle_duardin_106_tick(public.chaotic_match_turns,jsonb)'),
  ('chaotic_internal.settle_duardin_1x1(uuid,integer,text,boolean)'),
  ('chaotic_internal.settle_duardin_1x1_viper_tick(public.chaotic_match_turns,jsonb)'),
  ('chaotic_internal.validate_duardin_105_outcome(public.chaotic_preview_3x3_training_outcomes)'),
  ('chaotic_internal.validate_duardin_borrowed_105_outcome(public.chaotic_preview_3x3_training_outcomes)'),
  ('chaotic_internal.vento_105_has_revealed_bomb(public.chaotic_preview_3x3_private_equipment_checks)'),
  ('chaotic_internal.vento_105_has_revealed_bomb(uuid,integer,uuid,smallint,text,text)'),
  ('public.chaotic_allow_duardin_map_encounter(uuid,uuid,timestamp with time zone,double precision,double precision)'),
  ('public.chaotic_allow_duardin_scanner(uuid,uuid,timestamp with time zone)'),
  ('public.chaotic_authorize_duardin_capture(uuid,uuid,timestamp with time zone)'),
  ('public.chaotic_begin_duardin_map_encounter(uuid,double precision,double precision)'),
  ('public.chaotic_begin_duardin_scanner(uuid)'),
  ('public.chaotic_begin_preview_duardin_1x1(uuid,integer)'),
  ('public.chaotic_claim_duardin_capture(uuid)'),
  ('public.chaotic_continue_preview_3x3_bomb_205_turn(uuid,integer)'),
  ('public.chaotic_discard_duardin(text)'),
  ('public.chaotic_get_duardin_client_capabilities()'),
  ('public.chaotic_get_preview_1x1_bomb_205(uuid)'),
  ('public.chaotic_get_preview_1x1_viper_result(uuid)'),
  ('public.chaotic_get_preview_3x3_bomb_205(uuid)'),
  ('public.chaotic_list_duardin_map_encounters()'),
  ('public.chaotic_pass_turn_with_duardin_106(uuid,integer,jsonb)'),
  ('public.chaotic_preview_duardin_101_protection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_101_reflection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_104_protection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_104_reflection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_105_choose(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_105_decline(uuid,integer)'),
  ('public.chaotic_preview_duardin_105_knockouts(uuid)'),
  ('public.chaotic_preview_duardin_105_options(uuid,integer)'),
  ('public.chaotic_preview_duardin_105_reflection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_106_poison(uuid,integer)'),
  ('public.chaotic_preview_duardin_107_protection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_107_reflection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_110_protection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_110_reflection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_1x1_viper_turn(uuid,integer)'),
  ('public.chaotic_preview_duardin_attack_lock_protection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_attack_lock_reflection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_borrowed_105_protection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_borrowed_105_reflection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_capture(uuid)'),
  ('public.chaotic_preview_duardin_fallen_allies_protection(uuid,integer,text)'),
  ('public.chaotic_preview_duardin_fallen_allies_reflection(uuid,integer,text)'),
  ('public.chaotic_reserve_preview_3x3_bomb_205(uuid,integer,text)'),
  ('public.chaotic_respond_preview_1x1_bomb_205(uuid,integer,text,uuid)'),
  ('public.chaotic_respond_preview_3x3_bomb_205(uuid,integer,integer,text)'),
  ('public.chaotic_respond_preview_duardin_1x1(uuid,integer,text)'),
  ('public.chaotic_respond_preview_duardin_1x1_reflection(uuid,integer,text)'),
  ('public.chaotic_scan_duardin_frame(uuid,uuid,integer)'),
  ('public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(uuid,integer)'),
  ('public.chaotic_spend_preview_3x3_viper(uuid,integer)'),
  ('public.chaotic_target_preview_3x3_bomb_205(uuid,integer,uuid,integer)'),
  ('public.chaotic_target_preview_3x3_bomb_205(uuid,integer,uuid,integer,integer)')
), column_checks(table_name, column_name, expected) as (
 values
  -- Native columns named in UPDATE OF or WHEN by the new triggers.
  ('public.chaotic_match_turns', 'turn_no', 'present'),
  ('public.chaotic_preview_3x3_borrowed_105_plans', 'state', 'present'),
  ('public.chaotic_preview_3x3_defense_windows', 'status', 'present'),
  ('public.chaotic_preview_3x3_hp_wallets', 'creature_name', 'present'),
  ('public.chaotic_preview_hp_events', 'hp_after', 'present'),
  ('public.chaotic_preview_hp_events', 'hypothetical_applied_damage', 'present'),
  ('public.chaotic_preview_loadouts', 'creature_name', 'present'),
  ('public.chaotic_preview_mugic_token_wallets', 'creature_name', 'present'),
  ('public.chaotic_preview_mugic_token_wallets', 'remaining_tokens', 'present'),
  -- Columns the package adds to native tables.
  ('public.chaotic_preview_3x3_borrowed_105_base_events', 'duardin_prevented_damage', 'absent'),
  ('public.chaotic_preview_3x3_hp_wallets', 'bomb_205_revealed_turn', 'absent'),
  ('public.chaotic_preview_3x3_training_damage_events', 'duardin_prevented_damage', 'absent'),
  ('public.chaotic_preview_3x3_training_outcomes', 'bomb_205_blast_no', 'absent'),
  ('public.chaotic_preview_3x3_training_outcomes', 'bomb_205_source_turn', 'absent'),
  ('public.chaotic_preview_3x3_training_outcomes', 'duardin_reflection', 'absent'),
  ('public.chaotic_preview_3x3_training_outcomes', 'evidence_contact_turn', 'absent'),
  ('public.chaotic_preview_3x3_training_outcomes', 'viper_source_turn', 'absent')
), preparation as (
 select pg_get_functiondef(to_regprocedure('public.chaotic_prepare_preview_3x3_allies(uuid,integer,integer)')) as definition,
  $anchor$  card_name:=one_card->>'nome';$anchor$ as anchor
), native_constraints(table_name, constraint_name, expected) as (
 -- Native constraints that the release extends or replaces.
 values
  ('public.chaotic_preview_3x3_attack_spends', 'chaotic_preview_3x3_training_settlement_consistency', '9b4042b69da00776446379301200ff7d'),
  ('public.chaotic_preview_3x3_borrowed_105_base_events', 'chaotic_preview_3x3_borrowed_105_base_events_nonnegative_hp_che', 'af683c5816022f64f9643183ab18ed15'),
  ('public.chaotic_preview_3x3_hp_wallets', 'chaotic_preview_3x3_training_hp_bounds', '420d19200bae1001eb353cf1a52343bf'),
  ('public.chaotic_preview_3x3_training_damage_events', 'chaotic_preview_3x3_training_elemental_attack_catalog_check', 'cf3ee763186aec55a5f6399ec98a6828'),
  ('public.chaotic_preview_3x3_training_damage_events', 'chaotic_preview_3x3_training_elemental_hp_after', '3d2433b7b36c7e00c137347263d1bcb1'),
  ('public.chaotic_preview_3x3_training_knockouts', 'chaotic_preview_3x3_knockout_elemental_attack', '1a60bf0bb8d1f83357d2b6f9977541e4'),
  ('public.chaotic_preview_3x3_training_outcomes', 'chaotic_3x3_result_contact_v0184_fk', '780c00277e0e928f22762082bf062f1f')
), burst_constraints as (
 select c.convalidated, md5(pg_get_constraintdef(c.oid)) as fingerprint
 from pg_constraint c
 where c.conrelid=to_regclass('public.chaotic_preview_burst_order_plans')
), match_select_policies as (
 -- PUBLIC policies apply to authenticated, along with roles whose privileges it inherits.
 select p.* from pg_policy p
 where p.polrelid=to_regclass('public.chaotic_match_turns') and p.polcmd in ('r','*')
  and exists(select 1 from unnest(p.polroles) as granted(role_id)
   where case when role_id=0 then true else pg_has_role(to_regrole('authenticated'),role_id,'USAGE') end)
), realtime_publication as (
 select pubname, puballtables, pubinsert, pubupdate, pubdelete
 from pg_publication where pubname='supabase_realtime'
), native_realtime_tables(table_name, required_columns) as (
 -- The album bridge consumes the row payload. The DROME filters by room and then reloads it.
 values
  ('chaotic_game_nodes', array['user_id','node_path','data']::name[]),
  ('chaotic_lobbies', array['id']::name[]),
  ('chaotic_match_events', array['lobby_id']::name[]),
  ('chaotic_match_turns', array['lobby_id']::name[]),
  ('chaotic_preview_3x3_defense_windows', array['lobby_id']::name[]),
  ('chaotic_preview_3x3_training_damage_events', array['lobby_id']::name[]),
  ('chaotic_preview_3x3_training_knockouts', array['lobby_id']::name[]),
  ('chaotic_preview_3x3_training_outcomes', array['lobby_id']::name[])
), native_catalogs(table_name, required_columns, conflict_columns, conflicts) as (
 -- Match the guards in duardin-catalog.sql. Evaluate the probes only when the native columns exist.
 values
  ('public.chaotic_preview_card_reference',
   array['kind','card_id','card_name','energy_base','creature_elements','creature_stats']::name[],
   array['card_id','card_name','kind']::name[],
   $probe$select 1 from public.chaotic_preview_card_reference
    where kind='creature' and (card_id='17' or card_name='Duardin')
     and (card_id is distinct from '17' or card_name is distinct from 'Duardin'
      or energy_base is distinct from 70
      or creature_elements is distinct from '["fogo","terra"]'::jsonb
      or creature_stats is distinct from '{"coragem":90,"poder":55,"sabedoria":70,"velocidade":40,"energia":70}'::jsonb)
    limit 1$probe$),
  ('public.chaotic_preview_mugic_token_catalog', array['creature_name','starting_tokens']::name[],
   array['creature_name']::name[],
   $probe$select 1 from public.chaotic_preview_mugic_token_catalog
    where creature_name='Duardin' and starting_tokens<>2 limit 1$probe$)
), catalog_conflict_indexes(table_name, immediate) as (
 -- ON CONFLICT infers the indexed key columns regardless of order or included columns.
 select n.table_name, i.indimmediate
 from native_catalogs n join pg_index i on i.indrelid=to_regclass(n.table_name)
 where i.indisunique and i.indisvalid and i.indislive and i.indpred is null and i.indexprs is null
  and n.conflict_columns=array(
   select distinct a.attname collate "C" as key_name
   from unnest(i.indkey) with ordinality as key_column(attnum, position)
   join pg_attribute a on a.attrelid=i.indrelid and a.attnum=key_column.attnum
   where key_column.position<=i.indnkeyatts
   order by key_name)
), checks(object, expected, observed) as (
 select signature, expected, md5(pg_get_functiondef(to_regprocedure(signature))) from native_functions
 union all
 select name, 'present', case when to_regclass(name) is not null then 'present' end from native_relations
 union all
 select n.table_name||' Duardin catalog entry', 'compatible',
  case when c.relkind not in ('r','p') then 'not a table'
   when not n.required_columns <@ array(select a.attname from pg_attribute a
    where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped) then 'missing columns'
   when not has_table_privilege(c.oid,'SELECT') or row_security_active(c.oid) then 'cannot inspect all rows'
   when xpath_exists('/table/row', query_to_xml(n.conflicts,false,false,'')) then 'conflicting entry'
   else 'compatible' end
 from native_catalogs n join pg_class c on c.oid=to_regclass(n.table_name)
 union all
 select n.table_name||' Duardin conflict key', 'usable',
  case when bool_or(not i.immediate) then 'deferrable unique index'
   when bool_or(i.immediate) then 'usable' else 'missing matching unique index' end
 from native_catalogs n join pg_class c on c.oid=to_regclass(n.table_name)
 left join catalog_conflict_indexes i on i.table_name=n.table_name
 group by n.table_name
 union all
 select 'supabase_realtime publication', 'explicit tables',
  (select case when puballtables then 'FOR ALL TABLES' else 'explicit tables' end from realtime_publication)
 union all
 select 'supabase_realtime operations', 'insert,update,delete',
  concat_ws(',', case when pubinsert then 'insert' end,
   case when pubupdate then 'update' end, case when pubdelete then 'delete' end)
 from realtime_publication where not puballtables
 union all
 select 'supabase_realtime public.'||n.table_name, 'published',
  case when t.tablename is null then 'missing'
   when t.rowfilter is not null then 'row filter'
   when not (t.attnames @> n.required_columns) then 'missing columns: '||array_to_string(
    array(select c from unnest(n.required_columns) as required(c) where not (c=any(t.attnames))), ',')
   else 'published' end
 from realtime_publication p cross join native_realtime_tables n
 left join pg_publication_tables t on t.pubname=p.pubname and t.schemaname='public' and t.tablename=n.table_name
 where not p.puballtables
 union all
 select 'authenticated EXECUTE on '||signature, 'true',
  has_function_privilege(to_regrole('authenticated'),to_regprocedure(signature),'EXECUTE')::text from native_entry_points
 union all
 select table_name||'.'||trigger_name, expected,
  case t.tgenabled when 'D' then 'disabled' when 'R' then 'replica only' else md5(pg_get_triggerdef(t.oid)) end
 from native_triggers n
 left join pg_trigger t on t.tgrelid=to_regclass(n.table_name) and t.tgname=n.trigger_name and not t.tgisinternal
 union all
 select table_name||'.'||trigger_name, 'absent', case when t.oid is null then 'absent' else 'present' end
 from installation_triggers n
 left join pg_trigger t on t.tgrelid=to_regclass(n.table_name) and t.tgname=n.trigger_name
 union all
 select name, 'absent', case when to_regclass(name) is null then 'absent' else 'present' end from installation_markers
 union all
 select signature, 'absent', case when to_regprocedure(signature) is null then 'absent' else 'present' end
 from installation_functions
 union all
 select table_name||'.'||column_name, expected, case when a.attnum is null then 'absent' else 'present' end
 from column_checks c
 left join pg_attribute a on a.attrelid=to_regclass(c.table_name)
  and a.attname=c.column_name and a.attnum>0 and not a.attisdropped
 union all
 select 'authenticated SELECT on public.chaotic_match_turns', 'true',
  has_table_privilege(to_regrole('authenticated'),to_regclass('public.chaotic_match_turns'),'SELECT')::text
 union all
 select 'RLS on public.chaotic_match_turns', 'true',
  (select relrowsecurity::text from pg_class where oid=to_regclass('public.chaotic_match_turns'))
 union all
 select 'authenticated USAGE on schema auth', 'true',
  has_schema_privilege(to_regrole('authenticated'),to_regnamespace('auth'),'USAGE')::text
 union all
 select 'chaotic_match_member_read SELECT policy', 'e29722b48e8f48a44699d199a613489d',
  (select md5(pg_get_expr(polqual,polrelid)) from match_select_policies
   where polname='chaotic_match_member_read' and polcmd='r' and polpermissive
    and polroles=array[to_regrole('authenticated')::oid])
 union all
 select 'additional SELECT policies for authenticated on public.chaotic_match_turns', '0',
  (select count(*)::text from match_select_policies where polname<>'chaotic_match_member_read')
 union all
 select 'public.chaotic_prepare_preview_3x3_allies(uuid,integer,integer) anchor', '1',
  ((length(definition)-length(replace(definition,anchor,'')))/length(anchor))::text from preparation
 union all
 select constraint_name, expected,
  case when not c.convalidated then 'not validated' else md5(pg_get_constraintdef(c.oid)) end
 from native_constraints n
 left join pg_constraint c on c.conrelid=to_regclass(n.table_name) and c.conname=n.constraint_name
 union all
 select 'Burst expanded order validation when legacy check exists', 'valid',
  case when not exists(
   select 1 from burst_constraints where fingerprint='6c18501eb48f595d94617a93c106c181')
  or exists(
   select 1 from burst_constraints where fingerprint='749edc813f5daa8cadfe42a091752d68' and convalidated)
  then 'valid' else 'missing' end
)
select current_setting('server_version') as server_version, count(*) as checked,
 count(*) filter (where observed is distinct from expected) as mismatches,
 coalesce(jsonb_agg(jsonb_build_object('object',object,'expected',expected,'observed',observed) order by object)
  filter (where observed is distinct from expected),'[]'::jsonb) as differences
from checks;
commit;
