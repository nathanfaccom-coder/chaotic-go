-- Staging only. Install after duardin-scanner.sql.
begin;

alter table chaotic_internal.duardin_scanner_encounters
 add column latitude double precision,
 add column longitude double precision,
 add constraint duardin_marker_coordinates check(
  (latitude is null and longitude is null) or
  (latitude is not null and longitude is not null and latitude between -90 and 90 and longitude between -180 and 180)
 );

create function public.chaotic_allow_duardin_map_encounter(
 p_encounter_id uuid,p_owner_id uuid,p_available_until timestamptz,p_latitude double precision,p_longitude double precision
)
returns uuid language plpgsql security definer set search_path=''
as $fn$
begin
 if p_latitude is null or p_longitude is null or p_latitude not between -90 and 90 or p_longitude not between -180 and 180
 then raise exception 'Coordenadas inválidas para o marcador de Duardin';end if;

 perform public.chaotic_allow_duardin_scanner(p_encounter_id,p_owner_id,p_available_until);
 update chaotic_internal.duardin_scanner_encounters set latitude=p_latitude,longitude=p_longitude
  where encounter_id=p_encounter_id and latitude is null and started_at is null;
 if not exists(select 1 from chaotic_internal.duardin_scanner_encounters e where e.encounter_id=p_encounter_id
  and e.latitude=p_latitude and e.longitude=p_longitude)
 then raise exception 'Encontro iniciado sem marcador ou registrado com coordenadas diferentes';end if;
 return p_encounter_id;
end;
$fn$;
revoke all on function public.chaotic_allow_duardin_map_encounter(uuid,uuid,timestamptz,double precision,double precision)
 from public,anon,authenticated,service_role;
grant execute on function public.chaotic_allow_duardin_map_encounter(uuid,uuid,timestamptz,double precision,double precision)
 to service_role;

create function public.chaotic_list_duardin_map_encounters()
returns jsonb language sql stable security definer set search_path=''
as $fn$
 select coalesce(jsonb_agg(jsonb_build_object('encounter_id',e.encounter_id,'latitude',e.latitude,'longitude',e.longitude,
  'status',case when e.won_at is not null then 'won' when e.started_at is not null then 'active' else 'ready' end)
  order by e.available_until,e.encounter_id),'[]'::jsonb)
 from chaotic_internal.duardin_scanner_encounters e
 left join chaotic_internal.duardin_capture_receipts c on c.capture_id=e.encounter_id and c.owner_id=e.owner_id
 where e.owner_id=auth.uid() and e.latitude is not null and (
  (e.started_at is null and e.available_until>statement_timestamp()
   and exists(select 1 from chaotic_internal.duardin_capture_control where singleton and enabled)) or
  (e.won_at is null and e.started_at+interval '10 seconds'>statement_timestamp()) or
  (e.won_at is not null and c.claimed_at is null and c.expires_at>statement_timestamp())
 );
$fn$;
revoke all on function public.chaotic_list_duardin_map_encounters() from public,anon,authenticated,service_role;
grant execute on function public.chaotic_list_duardin_map_encounters() to authenticated;

-- Both entry points lock the same row before calling the shared scanner.
-- Keep locationless staging fixtures working without permitting a radar bypass.
create or replace function public.chaotic_begin_duardin_scanner(p_encounter_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 capture_enabled boolean:=chaotic_internal.lock_duardin_capture_admission();
 marker_latitude double precision;
begin
 select e.latitude into marker_latitude from chaotic_internal.duardin_scanner_encounters e
  where e.encounter_id=p_encounter_id and e.owner_id=auth.uid() for update;
 if not found then raise exception 'Encontro do scanner não autorizado';end if;
 if marker_latitude is not null then raise exception 'Abra o encontro de Duardin pelo radar';end if;
 return chaotic_internal.chaotic_begin_duardin_scanner(p_encounter_id,capture_enabled);
end;
$fn$;
revoke all on function public.chaotic_begin_duardin_scanner(uuid) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_begin_duardin_scanner(uuid) to authenticated;

create function public.chaotic_begin_duardin_map_encounter(
 p_encounter_id uuid,p_player_latitude double precision,p_player_longitude double precision
)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 capture_enabled boolean:=chaotic_internal.lock_duardin_capture_admission();
 encounter chaotic_internal.duardin_scanner_encounters;
 haversine double precision;
begin
 select * into encounter from chaotic_internal.duardin_scanner_encounters e
  where e.encounter_id=p_encounter_id and e.owner_id=auth.uid() and e.latitude is not null for update;
 if not found then raise exception 'Encontro do mapa não autorizado';end if;

 if encounter.started_at is null then
  if not capture_enabled then raise exception 'Captura de Duardin temporariamente suspensa';end if;
  if encounter.available_until<=clock_timestamp() then raise exception 'Encontro do mapa expirado';end if;
  if p_player_latitude is null or p_player_longitude is null
   or p_player_latitude not between -90 and 90 or p_player_longitude not between -180 and 180
  then raise exception 'Aguarde uma posição GPS válida para escanear Duardin';end if;

  -- The client supplies its current fix. The service owns the marker location.
  haversine:=sin(radians(encounter.latitude-p_player_latitude)/2)^2
   +cos(radians(p_player_latitude))*cos(radians(encounter.latitude))
   *sin(radians(encounter.longitude-p_player_longitude)/2)^2;
  if 2*6371000*asin(sqrt(least(1,greatest(0,haversine))))>1000
  then raise exception 'Fora de alcance. Aproxime-se a até 1000 m de Duardin';end if;
 end if;

 return chaotic_internal.chaotic_begin_duardin_scanner(p_encounter_id,capture_enabled);
end;
$fn$;
revoke all on function public.chaotic_begin_duardin_map_encounter(uuid,double precision,double precision)
 from public,anon,authenticated,service_role;
grant execute on function public.chaotic_begin_duardin_map_encounter(uuid,double precision,double precision) to authenticated;
commit;
