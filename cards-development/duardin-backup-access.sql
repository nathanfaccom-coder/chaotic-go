-- Compare native table access and row policies between the backup point and its restore.
begin isolation level repeatable read read only;
set local search_path = pg_catalog, pg_temp;
set local time zone 'UTC';
set local datestyle = 'ISO, YMD';

with tracked(relation) as (
 values ('chaotic_game_nodes'), ('chaotic_lobbies'), ('chaotic_match_turns'),
  ('chaotic_preview_loadouts'), ('chaotic_preview_3x3_allies'),
  ('chaotic_preview_3x3_hp_wallets'), ('chaotic_preview_3x3_defense_windows')
), client_roles(role_name) as (
 values ('anon'), ('authenticated'), ('service_role')
)
select jsonb_object_agg(t.relation, case when c.oid is null then null else jsonb_build_object(
 'owner', pg_get_userbyid(c.relowner),
 'rls', c.relrowsecurity,
 'rls_forced', c.relforcerowsecurity,
 'client_access', access.report,
 'policy_fingerprint', encode(sha256(convert_to(policies.report::text, 'UTF8')), 'hex')
) end) as access_report
from tracked t
join pg_namespace n on n.nspname='public'
left join pg_class c on c.relnamespace=n.oid and c.relname=t.relation and c.relkind in ('r','p')
left join lateral (
 select jsonb_object_agg(r.role_name, case when p.oid is null then null else jsonb_build_object(
  'schema_usage', has_schema_privilege(p.oid,n.oid,'USAGE'),
  'bypass_rls', p.rolbypassrls or p.rolsuper,
  'select', has_table_privilege(p.oid,c.oid,'SELECT'),
  'insert', has_table_privilege(p.oid,c.oid,'INSERT'),
  'update', has_table_privilege(p.oid,c.oid,'UPDATE'),
  'delete', has_table_privilege(p.oid,c.oid,'DELETE')
 ) end) as report
 from client_roles r left join pg_roles p on p.rolname=r.role_name
) access on true
left join lateral (
 select coalesce(jsonb_agg(jsonb_build_object(
  'name', p.polname, 'command', p.polcmd, 'permissive', p.polpermissive,
  'roles', array(select role_name from (
   select case when oid=0 then 'PUBLIC' else pg_get_userbyid(oid)::text end as role_name
   from unnest(p.polroles) as roles(oid)
  ) named_roles order by role_name collate "C"),
  'using', pg_get_expr(p.polqual,p.polrelid),
  'with_check', pg_get_expr(p.polwithcheck,p.polrelid)
 ) order by p.polname collate "C"), '[]'::jsonb) as report
 from pg_policy p where p.polrelid=c.oid
) policies on true;
commit;
