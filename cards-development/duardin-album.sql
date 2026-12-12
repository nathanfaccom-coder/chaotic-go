-- Staging only. Install after duardin-capture.sql.
begin;

alter table chaotic_internal.duardin_capture_receipts add column discarded_at timestamptz,
 add constraint duardin_discard_requires_claim check(discarded_at is null or claimed_at is not null);
create index duardin_claimed_capture_owner on chaotic_internal.duardin_capture_receipts(owner_id)
 where claimed_at is not null;

create function chaotic_internal.duardin_album_entries(album jsonb)
returns table(entry_key text,card jsonb) language sql immutable set search_path=''
as $fn$
 select (ordinality-1)::text,value
 from jsonb_array_elements(case when jsonb_typeof(album)='array' then album else '[]'::jsonb end) with ordinality
 union all
 select key,value from jsonb_each(case when jsonb_typeof(album)='object' then album else '{}'::jsonb end);
$fn$;

create function chaotic_internal.protect_claimed_duardin_album()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare
 issued record;
 removal record;
 instance_key text;
begin
 if tg_op<>'INSERT' and old.node_path='album' then
  for issued in
   select e.entry_key,e.card from chaotic_internal.duardin_album_entries(old.data) e
   join chaotic_internal.duardin_capture_receipts c on 'duardin-'||c.instance_id::text=e.card->>'id'
   where c.owner_id=old.user_id and c.claimed_at is not null and c.discarded_at is null
  loop
   if tg_op='DELETE' then
    -- Allow the foreign key cascade when the entire account is deleted.
    if exists(select 1 from auth.users u where u.id=old.user_id)
    then raise exception 'Use o descarte explícito para remover Duardin do álbum';end if;
    return old;
   end if;
   if new.node_path<>old.node_path or new.user_id<>old.user_id
   then raise exception 'Use o descarte explícito para remover Duardin do álbum';end if;
   if exists(select 1 from chaotic_internal.duardin_album_entries(new.data) e where e.card->>'id'=issued.card->>'id')
   then continue;end if;
   if jsonb_typeof(new.data)='array' then
    new.data:=new.data||jsonb_build_array(issued.card);
   elsif jsonb_typeof(new.data)='object' then
    instance_key:=case when new.data?issued.entry_key then issued.card->>'id' else issued.entry_key end;
    if new.data?instance_key then raise exception 'Chave do álbum conflita com a captura de Duardin';end if;
    new.data:=new.data||jsonb_build_object(instance_key,issued.card);
   else
    raise exception 'Formato do álbum não suportado para captura';
   end if;
  end loop;
 end if;

 if tg_op='DELETE' then return old;end if;
 if new.node_path='album' then
  -- Delete from highest array position first so earlier offsets stay valid.
  for removal in
   select e.entry_key from chaotic_internal.duardin_album_entries(new.data) e
   join chaotic_internal.duardin_capture_receipts c on 'duardin-'||c.instance_id::text=e.card->>'id'
   where c.owner_id=new.user_id and c.discarded_at is not null
   order by case when jsonb_typeof(new.data)='array' then e.entry_key::integer end desc
  loop
   if jsonb_typeof(new.data)='array' then new.data:=new.data-removal.entry_key::integer;
   else new.data:=new.data-removal.entry_key;end if;
  end loop;
 end if;
 return new;
end;
$fn$;

create trigger protect_claimed_duardin_album before insert or update or delete on public.chaotic_game_nodes
 for each row execute function chaotic_internal.protect_claimed_duardin_album();

create function public.chaotic_discard_duardin(p_instance_id text)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 capture chaotic_internal.duardin_capture_receipts;
 album jsonb;
begin
 select * into capture from chaotic_internal.duardin_capture_receipts c
  where c.owner_id=auth.uid() and c.claimed_at is not null and 'duardin-'||c.instance_id::text=p_instance_id for update;
 if not found then raise exception 'Descarte de Duardin não autorizado';end if;

 -- Match the lock order of chaotic_claim_duardin_capture.
 select data into album from public.chaotic_game_nodes
  where user_id=capture.owner_id and node_path='album' for update;
 if capture.discarded_at is null then
  update chaotic_internal.duardin_capture_receipts set discarded_at=statement_timestamp()
   where capture_id=capture.capture_id;
  -- The album trigger removes the instance that was explicitly discarded in this transaction.
  update public.chaotic_game_nodes set data=album,updated_at=statement_timestamp()
   where user_id=capture.owner_id and node_path='album' returning data into album;
 end if;
 return coalesce(album,'[]'::jsonb);
end;
$fn$;
revoke all on function chaotic_internal.duardin_album_entries(jsonb),chaotic_internal.protect_claimed_duardin_album()
 from public,anon,authenticated,service_role;
revoke all on function public.chaotic_discard_duardin(text) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_discard_duardin(text) to authenticated;
commit;
