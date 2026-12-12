-- Staging only. Install after duardin-album.sql and the 1x1 and 3x3 identity pilots.
begin;

create function chaotic_internal.normalize_duardin_combat_dna(p_stats jsonb)
returns jsonb language sql immutable set search_path=''
as $fn$
 select jsonb_object_agg(trait, (p_stats->>trait)::integer)
 from unnest(array['c','p','s','v','e']) as field(trait)
 where p_stats->>trait ~ '^[0-9]{1,3}$'
 having count(*)=5;
$fn$;

-- An operator may attest a preexisting copy only after verifying its origin.
-- No client can create or change an approval. Rescanning is the normal route.
create table chaotic_internal.duardin_combat_legacy_copies (
 owner_id uuid not null references auth.users(id) on delete cascade,
 creature_instance_id text not null check(
  creature_instance_id ~ '^[a-zA-Z0-9_-]{1,48}$' and creature_instance_id not like 'duardin-%'
 ),
 dna jsonb not null check((
  chaotic_internal.normalize_duardin_combat_dna(dna)=dna
  and (dna->>'c')::integer between 0 and 90 and (dna->>'p')::integer between 0 and 55
  and (dna->>'s')::integer between 0 and 70 and (dna->>'v')::integer between 0 and 40
  and (dna->>'e')::integer between 15 and 70
  and (dna->>'c')::integer%5=0 and (dna->>'p')::integer%5=0 and (dna->>'s')::integer%5=0
  and (dna->>'v')::integer%5=0 and (dna->>'e')::integer%5=0
 ) is true),
 approved_at timestamptz not null default statement_timestamp(),
 primary key(owner_id,creature_instance_id)
);
alter table chaotic_internal.duardin_combat_legacy_copies enable row level security;
revoke all on chaotic_internal.duardin_combat_legacy_copies from public,anon,authenticated,service_role;

create function chaotic_internal.assert_duardin_combat_provenance(p_owner uuid,p_instance_id text,p_dna jsonb)
returns void language plpgsql stable security invoker set search_path=''
as $fn$
declare
 approved_dna jsonb;
begin
 if p_instance_id like 'duardin-%' then
  if p_instance_id !~ '^duardin-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
  then raise exception 'Recibo de Duardin inválido para combate';end if;
  -- The caller already holds the album lock. Claim and discard lock the
  -- receipt first, so this read must not acquire an opposing row lock.
  select c.dna into approved_dna from chaotic_internal.duardin_capture_receipts c
   where c.instance_id=substring(p_instance_id from 9)::uuid
    and c.owner_id=p_owner and c.claimed_at is not null and c.discarded_at is null;
  if not found then raise exception 'Recibo de Duardin inválido para combate';end if;
 else
  select c.dna into approved_dna from chaotic_internal.duardin_combat_legacy_copies c
   where c.owner_id=p_owner and c.creature_instance_id=p_instance_id;
  if not found then raise exception 'Cópia antiga de Duardin sem procedência aprovada';end if;
 end if;
 if chaotic_internal.normalize_duardin_combat_dna(p_dna) is distinct from approved_dna
 then raise exception 'DNA do Duardin diverge do recibo ou da aprovação';end if;
end;
$fn$;

create function chaotic_internal.check_duardin_identity_provenance()
returns trigger language plpgsql security definer set search_path=''
as $fn$
begin
 perform chaotic_internal.assert_duardin_combat_provenance(new.actor_id,new.creature_instance_id,new.dna);
 return new;
end;
$fn$;

create trigger check_duardin_identity_provenance before insert on chaotic_internal.duardin_1x1_identity
 for each row execute function chaotic_internal.check_duardin_identity_provenance();
create trigger check_duardin_identity_provenance before insert on chaotic_internal.duardin_3x3_identity
 for each row execute function chaotic_internal.check_duardin_identity_provenance();

-- In 3x3, verify the card before the native preparation issues any ability
-- tokens. The identity trigger checks again when the native HP is frozen.
do $patch$
declare
 prep text:=pg_get_functiondef('public.chaotic_prepare_preview_3x3_allies(uuid,integer,integer)'::regprocedure);
 anchor text:=$anchor$  card_name:=one_card->>'nome';$anchor$;
 guard text:=$guard$
  if card_name='Duardin' then
   perform 1 from public.chaotic_game_nodes g
    where g.user_id=actor and g.node_path='album' and g.data=album for share;
   if not found then raise exception 'Álbum mudou durante a preparação de Duardin';end if;
   perform chaotic_internal.assert_duardin_combat_provenance(actor,card_id,one_card->'stats');
  end if;
$guard$;
begin
 if length(prep)-length(replace(prep,anchor,''))<>length(anchor)
 then raise exception 'A preparação original 3x3 mudou. Revise a validação de Duardin';end if;
 execute replace(prep,anchor,anchor||guard);
end;
$patch$;

revoke all on function chaotic_internal.normalize_duardin_combat_dna(jsonb),
 chaotic_internal.assert_duardin_combat_provenance(uuid,text,jsonb),
 chaotic_internal.check_duardin_identity_provenance() from public,anon,authenticated,service_role;
commit;
