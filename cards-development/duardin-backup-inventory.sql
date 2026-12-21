-- Read-only counts for comparing the recovered dataset with its backup point.
begin isolation level repeatable read read only;
set local search_path = pg_catalog, pg_temp;

with tracked(name) as (
 values
  ('auth.users'),
  ('auth.identities'),
  ('public.chaotic_game_nodes'),
  ('public.chaotic_lobbies'),
  ('public.chaotic_match_turns'),
  ('public.chaotic_match_events'),
  ('public.chaotic_preview_loadouts'),
  ('public.chaotic_preview_hp_wallets'),
  ('public.chaotic_preview_3x3_hp_wallets'),
  ('public.chaotic_preview_3x3_attack_spends'),
  ('public.chaotic_preview_3x3_defense_windows'),
  ('public.chaotic_preview_3x3_training_outcomes'),
  ('public.chaotic_training_match_history'),
  ('chaotic_internal.duardin_capture_receipts'),
  ('chaotic_internal.duardin_scanner_encounters'),
  ('chaotic_internal.duardin_scanner_presses'),
  ('supabase_migrations.schema_migrations'),
  ('storage.buckets'),
  ('storage.objects')
), relations as (
 select t.name, c.oid,
  case
   when c.oid is null then 'absent'
   when c.relkind not in ('r','p') then 'not a table'
   when not has_schema_privilege(n.oid,'USAGE')
    or not has_table_privilege(c.oid,'SELECT') or row_security_active(c.oid) then 'restricted'
   else 'counted'
  end as status
 from tracked t
 left join pg_namespace n on n.nspname=split_part(t.name,'.',1)
 left join pg_class c on c.relnamespace=n.oid and c.relname=split_part(t.name,'.',2)
)
select jsonb_agg(jsonb_build_object(
 'table',name,
 'status',status,
 'rows',case when status='counted' then
  (xpath('/table/row/total/text()',query_to_xml(
   format('select count(*) as total from %s',oid::regclass),false,false,'')))[1]::text::bigint
 end
) order by name collate "C") as inventory
from relations;
commit;
