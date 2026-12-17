-- Staging only. Requires the Duardin catalog and the original game-node schema.
-- Only a trusted service with a verified encounter may authorize a capture.
begin;

create schema if not exists chaotic_internal;
create table chaotic_internal.duardin_capture_control (
 singleton boolean primary key check (singleton),
 enabled boolean not null
);
-- Direct staging fixtures start open. The release package always commits paused.
insert into chaotic_internal.duardin_capture_control(singleton,enabled) values(true,true);
alter table chaotic_internal.duardin_capture_control enable row level security;
revoke all on chaotic_internal.duardin_capture_control from public,anon,authenticated,service_role;

-- Keep admission and the operator's pause ordered until the transaction ends.
create function chaotic_internal.lock_duardin_capture_admission()
returns boolean language sql set search_path=''
as $fn$
 select coalesce((select enabled from chaotic_internal.duardin_capture_control where singleton for share),false);
$fn$;
revoke all on function chaotic_internal.lock_duardin_capture_admission() from public,anon,authenticated,service_role;

create table chaotic_internal.duardin_capture_receipts (
 capture_id uuid primary key,
 owner_id uuid not null references auth.users(id) on delete cascade,
 expires_at timestamptz not null,
 instance_id uuid not null unique default pg_catalog.gen_random_uuid(),
 dna jsonb not null,
 claimed_at timestamptz,
 discarded_at timestamptz,
 constraint duardin_discard_requires_claim check(discarded_at is null or claimed_at is not null)
);
alter table chaotic_internal.duardin_capture_receipts enable row level security;
revoke all on chaotic_internal.duardin_capture_receipts from public,anon,authenticated,service_role;

create function chaotic_internal.issue_duardin_capture(p_capture_id uuid,p_owner_id uuid,p_expires_at timestamptz)
returns uuid language plpgsql set search_path=''
as $fn$
declare
 registered chaotic_internal.duardin_capture_receipts;
 limits jsonb;
 rolled jsonb;
begin
 if p_capture_id is null or p_owner_id is null or p_expires_at is null or not pg_catalog.isfinite(p_expires_at)
 then raise exception 'Dados inválidos para autorizar a captura';end if;

 select * into registered from chaotic_internal.duardin_capture_receipts where capture_id=p_capture_id;
 if not found then
  if p_expires_at<=clock_timestamp() then raise exception 'Autorização de captura expirada';end if;
  select creature_stats into limits from public.chaotic_preview_card_reference
   where kind='creature' and card_id='17' and card_name='Duardin'
    and creature_elements='["fogo","terra"]'::jsonb and energy_base=70;
  if limits is distinct from '{"coragem":90,"poder":55,"sabedoria":70,"velocidade":40,"energia":70}'::jsonb
  then raise exception 'Catálogo do Duardin divergente';end if;

  -- Each trait is an independent uniform draw among its legal multiples of five.
  select jsonb_object_agg(field.key,field.minimum+
   5*floor(random()*(((limits->>field.trait)::integer-field.minimum)/5+1))::integer)
  into rolled from (values ('c','coragem',0),('p','poder',0),('s','sabedoria',0),('v','velocidade',0),('e','energia',15))
   field(key,trait,minimum);
  insert into chaotic_internal.duardin_capture_receipts(capture_id,owner_id,expires_at,dna)
   values(p_capture_id,p_owner_id,p_expires_at,rolled) on conflict(capture_id) do nothing;
  -- A new receipt can wait on an uncommitted insert for the same capture.
  if found and p_expires_at<=clock_timestamp() then raise exception 'Autorização de captura expirada';end if;
  select * into strict registered from chaotic_internal.duardin_capture_receipts where capture_id=p_capture_id;
 end if;
 if registered.owner_id is distinct from p_owner_id or registered.expires_at is distinct from p_expires_at
 then raise exception 'Captura já autorizada com dados diferentes';end if;
 return registered.capture_id;
end;
$fn$;
revoke all on function chaotic_internal.issue_duardin_capture(uuid,uuid,timestamptz)
 from public,anon,authenticated,service_role;

create function public.chaotic_authorize_duardin_capture(p_capture_id uuid,p_owner_id uuid,p_expires_at timestamptz)
returns uuid language plpgsql security definer set search_path=''
as $fn$
begin
 if not chaotic_internal.lock_duardin_capture_admission() and not exists(
  select 1 from chaotic_internal.duardin_capture_receipts where capture_id=p_capture_id)
 then raise exception 'Captura de Duardin temporariamente suspensa';end if;
 return chaotic_internal.issue_duardin_capture(p_capture_id,p_owner_id,p_expires_at);
end;
$fn$;
revoke all on function public.chaotic_authorize_duardin_capture(uuid,uuid,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_authorize_duardin_capture(uuid,uuid,timestamptz) to service_role;

create function chaotic_internal.describe_duardin_capture(
 capture chaotic_internal.duardin_capture_receipts,p_checked_at timestamptz
)
returns jsonb language plpgsql stable security invoker set search_path='' set timezone='UTC'
as $fn$
begin
 if auth.uid() is null then raise exception 'Faça login para resgatar a captura';end if;
 if capture.capture_id is null or capture.owner_id is distinct from auth.uid()
 then raise exception 'Captura de Duardin não autorizada';end if;
 if capture.claimed_at is null and capture.expires_at<=p_checked_at
 then raise exception 'Autorização de captura expirada' using errcode='PDU01';end if;
 return jsonb_build_object('capture_id',capture.capture_id,'catalog_id',17,
  'expires_at',capture.expires_at,'claimed_at',capture.claimed_at,
  'card',jsonb_build_object('id','duardin-'||capture.instance_id::text,'nome','Duardin','tribo','Azul',
   'tipoCarta','Criatura','tipo','Líder','img','cartas/criaturas/azul/duardin.png',
   'favorito',false,'quantidade',1,'elementos',jsonb_build_array('Fogo','Terra'),'stats',capture.dna));
end;
$fn$;
revoke all on function chaotic_internal.describe_duardin_capture(chaotic_internal.duardin_capture_receipts,timestamptz)
 from public,anon,authenticated,service_role;

create function public.chaotic_preview_duardin_capture(p_capture_id uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare
 capture chaotic_internal.duardin_capture_receipts;
 receipt jsonb;
begin
 select * into capture from chaotic_internal.duardin_capture_receipts
  where capture_id=p_capture_id and owner_id=auth.uid();
 receipt:=chaotic_internal.describe_duardin_capture(capture,statement_timestamp());
 if capture.discarded_at is not null then
  return receipt||'{"discarded":true}'::jsonb;
 end if;
 return receipt;
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_capture(uuid) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_preview_duardin_capture(uuid) to authenticated;

create function public.chaotic_claim_duardin_capture(p_capture_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 caller uuid:=auth.uid();
 capture chaotic_internal.duardin_capture_receipts;
 receipt jsonb;
 card jsonb;
 card_id text;
 album jsonb;
 claim_time timestamptz;
begin
 select * into capture from chaotic_internal.duardin_capture_receipts
  where capture_id=p_capture_id and owner_id=caller for update;
 receipt:=chaotic_internal.describe_duardin_capture(capture,clock_timestamp());
 if capture.claimed_at is not null then return receipt;end if;
 card:=receipt->'card';
 card_id:=card->>'id';

 -- Concurrent claims hold a per-encounter lock, then serialize edits to the album.
 insert into public.chaotic_game_nodes(user_id,node_path,data) values(caller,'album','[]'::jsonb)
  on conflict(user_id,node_path) do nothing;
 select data into strict album from public.chaotic_game_nodes where user_id=caller and node_path='album' for update;
 if jsonb_typeof(album)='array' then
  if exists(select 1 from jsonb_array_elements(album) entry where entry.value->>'id'=card_id)
  then raise exception 'Instância da captura já existe no álbum';end if;
  album:=album||jsonb_build_array(card);
 elsif jsonb_typeof(album)='object' then
  if album?card_id or exists(select 1 from jsonb_each(album) entry where entry.value->>'id'=card_id)
  then raise exception 'Instância da captura já existe no álbum';end if;
  album:=album||jsonb_build_object(card_id,card);
 else
  raise exception 'Formato do álbum não suportado para captura';
 end if;
 -- Recheck the deadline after locking the album, which can wait independently of the receipt.
 claim_time:=clock_timestamp();
 perform chaotic_internal.describe_duardin_capture(capture,claim_time);
 update public.chaotic_game_nodes set data=album,updated_at=claim_time
  where user_id=caller and node_path='album';
 update chaotic_internal.duardin_capture_receipts set claimed_at=claim_time
  where capture_id=p_capture_id returning * into capture;
 return chaotic_internal.describe_duardin_capture(capture,claim_time);
end;
$fn$;
revoke all on function public.chaotic_claim_duardin_capture(uuid) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_claim_duardin_capture(uuid) to authenticated;
commit;
