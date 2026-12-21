-- Compare native combat records at the same backup point before installing the release.
begin isolation level repeatable read read only;
set local search_path = pg_catalog, pg_temp;
set local row_security = off;
set local time zone 'UTC';

with combat_rows(relation, payload) as (
 select 'chaotic_preview_loadouts', to_jsonb(l) from public.chaotic_preview_loadouts l
 union all
 select 'chaotic_preview_3x3_allies', to_jsonb(a) from public.chaotic_preview_3x3_allies a
 union all
 select 'chaotic_preview_3x3_hp_wallets', to_jsonb(w) from public.chaotic_preview_3x3_hp_wallets w
 union all
 select 'chaotic_preview_3x3_attack_spends', to_jsonb(s) from public.chaotic_preview_3x3_attack_spends s
 union all
 select 'chaotic_preview_3x3_defense_windows', to_jsonb(d) from public.chaotic_preview_3x3_defense_windows d
), tracked(relation) as (
 values ('chaotic_preview_loadouts'), ('chaotic_preview_3x3_allies'),
  ('chaotic_preview_3x3_hp_wallets'), ('chaotic_preview_3x3_attack_spends'),
  ('chaotic_preview_3x3_defense_windows')
), row_hashes as (
 select relation, sha256(convert_to(payload::text, 'UTF8')) as row_hash from combat_rows
), fingerprints as (
 select t.relation, encode(sha256(coalesce(string_agg(h.row_hash, ''::bytea
  order by h.row_hash), ''::bytea)), 'hex') as fingerprint
 from tracked t left join row_hashes h using (relation)
 group by t.relation
)
select jsonb_object_agg(relation, fingerprint) as combat_values from fingerprints;
commit;
