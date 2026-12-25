import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(new URL('../supabase/migrations/20261222183400_combat_availability_valid_cards.sql', import.meta.url), 'utf8');
const declaration = sql.match(/'can_declare_creature',\s*\(([\s\S]*?)\),\s*'can_declare_attack'/)?.[1] ?? '';
const attack = sql.match(/'can_declare_attack',\s*\(([\s\S]*?)\n\s*\)\s*\n\s*\);/)?.[1] ?? '';

test('creature availability requires a nonempty slot array and denies null', () => {
  assert.match(declaration, /and coalesce\(jsonb_array_length\(v_slots\),\s*0\)\s*>\s*0/);
  assert.match(sql, /coalesce\(jsonb_agg\(s\.slot order by s\.slot\),\s*'\[\]'::jsonb\)/);
});

test('creature and attack availability preserve turn and existing-action guards', () => {
  for (const action of [declaration, attack]) {
    assert.match(action, /v_match\.status = 'active' and v_match\.current_player = v_actor/);
    assert.match(action, /v_lobby\.status = 'ready' and v_lobby\.expires_at > now\(\)/);
    assert.match(action, /v_match\.turn_no between 1 and 120/);
    assert.match(action, /not v_has_turn_action/);
  }
  assert.match(declaration, /not v_has_creature/);
  assert.match(attack, /and v_has_creature/);
  assert.match(attack, /and coalesce\(jsonb_array_length\(v_slots\),\s*0\)\s*>\s*0/);
});

test('availability is read-only, invoker scoped and private to the actor', () => {
  assert.match(sql, /stable\s+security invoker\s+set search_path = ''/i);
  assert.match(sql, /v_actor uuid := auth\.uid\(\)/);
  assert.equal((sql.match(/and \(host_id = v_actor or guest_id = v_actor\)/g) ?? []).length, 2);
  assert.match(sql, /where g\.user_id = v_actor/);
  assert.match(sql, /revoke all on function public\.chaotic_my_combat_action_availability\(uuid\) from public, anon/);
  assert.match(sql, /grant execute on function public\.chaotic_my_combat_action_availability\(uuid\) to authenticated/);
});

test('effective availability requires valid card content for both actions', () => {
  for (const action of [declaration, attack]) {
    assert.match(action, /and v_has_valid_card/);
  }
  assert.match(sql, /c\.pos <= 20/);
  assert.match(sql, /length\(c\.card_id\) between 1 and 48/);
  assert.match(sql, /jsonb_typeof\(d\.data->/);
});
