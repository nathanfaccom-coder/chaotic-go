-- Staging only. Install after duardin-capture.sql. The trusted map service
-- grants an eligible encounter, then the server times and validates the scan.
begin;

create table chaotic_internal.duardin_scanner_encounters (
 encounter_id uuid primary key,
 owner_id uuid not null references auth.users(id) on delete cascade,
 available_until timestamptz not null,
 started_at timestamptz,
 targets jsonb,
 frames jsonb,
 hit_targets integer[] not null default '{}',
 won_at timestamptz,
 check((started_at is null)=(targets is null) and (started_at is null)=(frames is null)),
 check(targets is null or jsonb_array_length(targets)=4),
 check(frames is null or jsonb_array_length(frames)=25),
 check(won_at is null or (started_at is not null and cardinality(hit_targets)=4))
);
create table chaotic_internal.duardin_scanner_presses (
 encounter_id uuid not null references chaotic_internal.duardin_scanner_encounters(encounter_id) on delete cascade,
 request_id uuid not null,
 frame integer not null check(frame between 0 and 24),
 receipt jsonb not null,
 primary key(encounter_id,request_id),
 unique(encounter_id,frame)
);
alter table chaotic_internal.duardin_scanner_encounters enable row level security;
alter table chaotic_internal.duardin_scanner_presses enable row level security;
revoke all on chaotic_internal.duardin_scanner_encounters,chaotic_internal.duardin_scanner_presses
 from public,anon,authenticated,service_role;

create function public.chaotic_allow_duardin_scanner(p_encounter_id uuid,p_owner_id uuid,p_available_until timestamptz)
returns uuid language plpgsql security definer set search_path=''
as $fn$
begin
 if p_encounter_id is null or p_owner_id is null or p_available_until is null or not isfinite(p_available_until)
 then raise exception 'Dados inválidos para o encontro de Duardin';end if;
 if not chaotic_internal.lock_duardin_capture_admission()
 then raise exception 'Captura de Duardin temporariamente suspensa';end if;
 insert into chaotic_internal.duardin_scanner_encounters(encounter_id,owner_id,available_until)
 select p_encounter_id,p_owner_id,p_available_until where p_available_until>clock_timestamp()
 on conflict(encounter_id) do nothing;
 -- A concurrent insert can delay a new grant past its deadline. An identical existing grant is a replay.
 if (found and p_available_until<=clock_timestamp())
  or not exists(select 1 from chaotic_internal.duardin_scanner_encounters e where e.encounter_id=p_encounter_id
   and e.owner_id=p_owner_id and e.available_until=p_available_until)
 then raise exception 'Encontro expirado ou já registrado com dados diferentes';end if;
 return p_encounter_id;
end;
$fn$;
revoke all on function public.chaotic_allow_duardin_scanner(uuid,uuid,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_allow_duardin_scanner(uuid,uuid,timestamptz) to service_role;

create function chaotic_internal.chaotic_begin_duardin_scanner(p_encounter_id uuid,p_capture_enabled boolean)
returns jsonb language plpgsql set search_path='' set timezone='UTC'
as $fn$
declare
 run chaotic_internal.duardin_scanner_encounters;
 target_positions jsonb;
 reticle_frames jsonb;
 target_order integer[];
 sampled_at timestamptz;
begin
 select * into run from chaotic_internal.duardin_scanner_encounters e
  where e.encounter_id=p_encounter_id and e.owner_id=auth.uid() for update;
 if not found then raise exception 'Encontro do scanner não autorizado';end if;
 if run.started_at is null then
  if not p_capture_enabled then raise exception 'Captura de Duardin temporariamente suspensa';end if;
  if run.available_until<=clock_timestamp() then raise exception 'Encontro do scanner expirado';end if;
  -- Use the scanner's percentage coordinates and provide two consecutive
  -- alignment frames for each target in a random order.
  select jsonb_agg(jsonb_build_object('x',x+floor(random()*15)::integer,'y',y+floor(random()*15)::integer) order by id),
   array_agg(id order by random()) into target_positions,target_order
   from (values (0,25,25),(1,61,25),(2,25,61),(3,61,61)) t(id,x,y);
  select jsonb_agg(coalesce(target_positions->(target_order[case
   when f between 2 and 3 then 1 when f between 7 and 8 then 2
   when f between 13 and 14 then 3 when f between 19 and 20 then 4 end]),
   jsonb_build_object('x',10+floor(random()*81)::integer,'y',10+floor(random()*81)::integer)) order by f)
  into reticle_frames from generate_series(0,24) f;
  update chaotic_internal.duardin_scanner_encounters set started_at=clock_timestamp(),targets=target_positions,frames=reticle_frames
   where encounter_id=p_encounter_id returning * into run;
 end if;
 sampled_at:=clock_timestamp();
 return jsonb_build_object('encounter_id',run.encounter_id,'started_at',run.started_at,'server_time',sampled_at,
  'targets',run.targets,'frames',run.frames,'hits',run.hit_targets,'frame_ms',400,'duration_ms',10000,
  'status',case when run.won_at is not null then 'won' when sampled_at>=run.started_at+interval '10 seconds'
   then 'expired' else 'active' end);
end;
$fn$;
revoke all on function chaotic_internal.chaotic_begin_duardin_scanner(uuid,boolean) from public,anon,authenticated,service_role;

create function public.chaotic_begin_duardin_scanner(p_encounter_id uuid)
returns jsonb language sql security definer set search_path=''
as $fn$
 select chaotic_internal.chaotic_begin_duardin_scanner(p_encounter_id,chaotic_internal.lock_duardin_capture_admission());
$fn$;
revoke all on function public.chaotic_begin_duardin_scanner(uuid) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_begin_duardin_scanner(uuid) to authenticated;

create function public.chaotic_scan_duardin_frame(p_encounter_id uuid,p_request_id uuid,p_frame integer)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 run chaotic_internal.duardin_scanner_encounters;
 previous chaotic_internal.duardin_scanner_presses;
 pressed_at timestamptz;
 current_frame integer;
 reticle jsonb;
 hits integer[];
 completed boolean;
 result jsonb;
begin
 if p_request_id is null or p_frame is null or p_frame not between 0 and 24
 then raise exception 'Leitura inválida do scanner';end if;
 select * into run from chaotic_internal.duardin_scanner_encounters e
  where e.encounter_id=p_encounter_id and e.owner_id=auth.uid() for update;
 if not found or run.started_at is null then raise exception 'Encontro do scanner não iniciado ou não autorizado';end if;
 select * into previous from chaotic_internal.duardin_scanner_presses
  where encounter_id=p_encounter_id and request_id=p_request_id;
 if found then
  if previous.frame is distinct from p_frame then raise exception 'Leitura já registrada em outro quadro';end if;
  return previous.receipt;
 end if;
 if run.won_at is not null then return jsonb_build_object('status','won','hits',run.hit_targets);end if;
 pressed_at:=clock_timestamp();
 if pressed_at>=run.started_at+interval '10 seconds' then raise exception 'Tempo do scanner expirado';end if;
 current_frame:=floor(extract(epoch from pressed_at-run.started_at)*1000/400)::integer;
 if p_frame not between greatest(0,current_frame-1) and current_frame
 then raise exception 'Quadro do scanner fora da janela';end if;
 if exists(select 1 from chaotic_internal.duardin_scanner_presses
  where encounter_id=p_encounter_id and frame=p_frame)
 then raise exception 'Quadro do scanner já registrado';end if;

 reticle:=run.frames->p_frame;
 select coalesce(array_agg(target.id::integer-1 order by target.id),'{}') into hits
 from jsonb_array_elements(run.targets) with ordinality target(position,id)
 where (target.id::integer-1)=any(run.hit_targets)
  or ((target.position->>'x')::integer-(reticle->>'x')::integer)^2
   + ((target.position->>'y')::integer-(reticle->>'y')::integer)^2<=64;
 completed:=cardinality(hits)=4;
 if completed then
  perform chaotic_internal.issue_duardin_capture(run.encounter_id,run.owner_id,pressed_at+interval '10 minutes');
 end if;
 update chaotic_internal.duardin_scanner_encounters set hit_targets=hits,
  won_at=case when completed then pressed_at end where encounter_id=p_encounter_id;
 result:=jsonb_build_object('status',case when completed then 'won' else 'active' end,'hits',hits);
 insert into chaotic_internal.duardin_scanner_presses(encounter_id,request_id,frame,receipt)
  values(p_encounter_id,p_request_id,p_frame,result);
 return result;
end;
$fn$;
revoke all on function public.chaotic_scan_duardin_frame(uuid,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_scan_duardin_frame(uuid,uuid,integer) to authenticated;
commit;
