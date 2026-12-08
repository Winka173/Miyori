create table miyori_cloud.booth_sessions (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null references miyori_cloud.couples(id),
  host_id uuid not null,
  request_id uuid not null,
  frame_count smallint not null check (frame_count in (2,4,6,8)),
  template_index smallint not null check (template_index between 0 and 5),
  template_version smallint not null default 1 check (template_version = 1),
  mode text not null check (mode in (
    'Matching Pose','Heart Challenge','Long Distance Hug','Mirror Pose',
    'Surprise Photobooth','Same Moment','Custom Pose','Free Style'
  )),
  instruction text not null check (length(instruction) <= 150),
  shoot_at timestamptz,
  state text not null default 'invited' check (state in (
    'invited','shooting','review','completed','cancelled','expired'
  )),
  revision integer not null default 1,
  host_ready boolean not null default false,
  guest_ready boolean not null default false,
  host_approved boolean not null default false,
  guest_approved boolean not null default false,
  print_id uuid references miyori_cloud.photos(id),
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null default clock_timestamp() + interval '7 days',
  finished_at timestamptz,
  unique (couple_id,id),
  unique (couple_id,request_id),
  foreign key (couple_id,host_id) references miyori_cloud.members(couple_id,account_id)
);
create index miyori_booth_room on miyori_cloud.booth_sessions(couple_id,created_at desc,id desc);
create index miyori_booth_expiry on miyori_cloud.booth_sessions(expires_at)
  where state in ('invited','shooting','review');
alter table miyori_cloud.booth_sessions enable row level security;
revoke all on miyori_cloud.booth_sessions from public,anon,authenticated;

alter table miyori_cloud.photos
  add column booth_id uuid,
  add column booth_slot smallint,
  add column booth_base integer,
  add column expected_bytes integer,
  add constraint miyori_photo_booth_couple foreign key (couple_id,booth_id)
    references miyori_cloud.booth_sessions(couple_id,id),
  add constraint miyori_photo_booth_fields check (
    (booth_id is null and booth_slot is null and booth_base is null and expected_bytes is null)
    or (booth_id is not null and booth_slot is not null and booth_slot between -1 and 3
        and booth_base is not null and expected_bytes is not null and expected_bytes between 32 and 6000000)
  );
drop index miyori_cloud.miyori_photo_live_digest;
create unique index miyori_photo_live_digest
  on miyori_cloud.photos(couple_id,sha256) where status in ('reserved','ready') and booth_id is null;
create unique index miyori_booth_current_photo
  on miyori_cloud.photos(booth_id,account_id,booth_slot) where status = 'ready' and booth_id is not null;
create index miyori_booth_assets on miyori_cloud.photos(booth_id,status) where booth_id is not null;

alter table miyori_cloud.notifications drop constraint miyori_notice_kind,
  add constraint miyori_notice_kind check (kind in (
    'partner_joined','plan_added','plan_changed','plan_removed','question_answered','love_ping','booth_invited','booth_review'
  ));

create function miyori_cloud.booth_signal(room uuid) returns void
language sql set search_path = '' as $$
  select realtime.send('{}'::jsonb,'booth','miyori-v3:' || m.account_id::text,true)
  from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
$$;

create function public.miyori_v3_booth_create(
  room uuid, operation uuid, frames smallint, template smallint, version smallint,
  shooting_mode text, pose text, moment timestamptz default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); b miyori_cloud.booth_sessions;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  if operation is null or version is distinct from 1 or shooting_mode is null
    or frames is null or frames not in (2,4,6,8) or template is null or template not between 0 and 5
    or pose is null or length(pose) > 150
    or (shooting_mode = 'Custom Pose' and trim(pose) = '')
    or (moment is not null and shooting_mode <> 'Same Moment')
  then raise exception 'Invalid Photobooth setup' using errcode = '22023'; end if;

  select * into b from miyori_cloud.booth_sessions s where s.couple_id = room and s.request_id = operation;
  if found then
    if (b.host_id,b.frame_count,b.template_index,b.template_version,b.mode,b.instruction,b.shoot_at)
      is distinct from (actor,frames,template,version,shooting_mode,trim(pose),moment)
    then raise exception 'Photobooth operation already used' using errcode = '23505'; end if;
    return b.id;
  end if;
  if moment is not null and (moment < statement_timestamp() - interval '5 minutes'
      or moment > statement_timestamp() + interval '7 days') then
    raise exception 'Photobooth time is outside the session' using errcode = '22023';
  end if;
  if (select count(*) from miyori_cloud.booth_sessions s where s.couple_id = room
      and s.state in ('invited','shooting','review') and s.expires_at > statement_timestamp()) >= 3 then
    raise exception 'Three Photobooth sessions are already open' using errcode = '54000';
  end if;
  if (select count(*) from miyori_cloud.booth_sessions s where s.couple_id = room
      and s.created_at > statement_timestamp() - interval '1 hour') >= 8 then
    raise exception 'Wait before inviting your partner again' using errcode = '54000';
  end if;
  insert into miyori_cloud.booth_sessions(couple_id,host_id,request_id,frame_count,template_index,mode,instruction,shoot_at)
    values(room,actor,operation,frames,template,shooting_mode,trim(pose),moment) returning * into b;
  perform miyori_cloud.notify_partner(room,actor,'booth_invited',b.id,b.id);
  perform miyori_cloud.booth_signal(room);
  return b.id;
end;
$$;

create function miyori_cloud.booth_status(b miyori_cloud.booth_sessions, actor uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id',b.id,'state',case when b.state in ('invited','shooting','review') and b.expires_at <= clock_timestamp()
      then 'expired' else b.state end,
    'revision',b.revision,'frames',b.frame_count,'template',b.template_index,'version',b.template_version,
    'mode',b.mode,'instruction',b.instruction,'shoot_at',b.shoot_at,'created_at',b.created_at,
    'expires_at',b.expires_at,'finished_at',b.finished_at,'host',b.host_id = actor,
    'host_ready',b.host_ready,'guest_ready',b.guest_ready,
    'approved',case when b.host_id = actor then b.host_approved else b.guest_approved end,
    'other_approved',case when b.host_id = actor then b.guest_approved else b.host_approved end,
    'print',b.print_id
  );
$$;

create function public.miyori_v3_booth_list(room uuid, before_time timestamptz default null, before_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room,actor);
  if (before_time is null) <> (before_id is null) then
    raise exception 'Invalid Photobooth cursor' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(miyori_cloud.booth_status(s,actor) order by s.created_at desc,s.id desc),'[]'::jsonb)
    into result from (
      select b.* from miyori_cloud.booth_sessions b where b.couple_id = room
        and (before_time is null or (b.created_at,b.id) < (before_time,before_id))
      order by b.created_at desc,b.id desc limit 24
    ) s;
  return result;
end;
$$;

create function public.miyori_v3_booth_view(room uuid, session uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); b miyori_cloud.booth_sessions; assets jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room,actor);
  select * into strict b from miyori_cloud.booth_sessions s where s.id = session and s.couple_id = room;
  select coalesce(jsonb_agg(jsonb_build_object(
      'id',p.id,'slot',p.booth_slot,'mine',p.account_id = actor,'host',p.account_id = b.host_id
    ) order by p.booth_slot,p.account_id),'[]'::jsonb)
    into assets from miyori_cloud.photos p
    where p.booth_id = session and miyori_cloud.booth_asset_visible(b,p,actor);
  return miyori_cloud.booth_status(b,actor) || jsonb_build_object('assets',assets);
exception when no_data_found then
  raise exception 'Photobooth session is unavailable' using errcode = '42501';
end;
$$;

create function public.miyori_v3_booth_action(
  room uuid, session uuid, version smallint, expected integer, action text, candidate uuid default null
) returns text language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); b miyori_cloud.booth_sessions; is_host boolean;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  select * into b from miyori_cloud.booth_sessions s where s.id = session and s.couple_id = room;
  if not found then raise exception 'Photobooth session is unavailable' using errcode = '42501'; end if;
  if version is distinct from b.template_version then return 'version'; end if;
  if expected is distinct from b.revision then return 'conflict'; end if;
  if b.state in ('cancelled','expired') or (b.state <> 'completed' and b.expires_at <= clock_timestamp()) then
    return 'expired';
  end if;
  is_host := b.host_id = actor;
  if action = 'join' and b.state = 'invited' and not is_host then
    update miyori_cloud.booth_sessions set state = 'shooting' where id = session;
  elsif action = 'submit' and b.state in ('shooting','review') and (is_host or b.host_ready) then
    if (select count(*) from miyori_cloud.photos p where p.booth_id = session and p.status = 'ready'
       and p.account_id = actor and p.booth_slot >= 0) <> b.frame_count / 2 then return 'frames'; end if;
    if (is_host and b.host_ready) or (not is_host and b.guest_ready) then return 'applied'; end if;
    update miyori_cloud.booth_sessions set
      host_ready = is_host or b.host_ready, guest_ready = not is_host or b.guest_ready,
      state = case when (is_host or b.host_ready) and (not is_host or b.guest_ready)
        then 'review' else 'shooting' end where id = session;
  elsif action = 'approve' and b.state = 'review' and b.print_id is not null and b.print_id = candidate then
    if (is_host and b.host_approved) or (not is_host and b.guest_approved) then return 'applied'; end if;
    update miyori_cloud.booth_sessions set
      host_approved = is_host or b.host_approved, guest_approved = not is_host or b.guest_approved,
      state = case when (is_host or b.host_approved) and (not is_host or b.guest_approved)
        then 'completed' else 'review' end,
      finished_at = case when (is_host or b.host_approved) and (not is_host or b.guest_approved)
        then clock_timestamp() end
      where id = session returning * into b;
    if b.state = 'completed' then
      update miyori_cloud.photos p set status = 'removed',purge_after = clock_timestamp() + interval '5 minutes'
        where p.booth_id = session and p.id <> b.print_id and p.status in ('reserved','ready');
    end if;
  elsif action = 'reset_frames' and b.state in ('shooting','review') then
    update miyori_cloud.photos p set status = 'removed',purge_after = clock_timestamp() + interval '5 minutes'
      where p.booth_id = session and p.status in ('reserved','ready')
        and (p.account_id = actor or p.booth_slot = -1);
    update miyori_cloud.booth_sessions set state = 'shooting', print_id = null,
      host_ready = b.host_ready and not is_host,guest_ready = b.guest_ready and is_host,
      host_approved = false,guest_approved = false where id = session;
  elsif (action = 'cancel' and b.state in ('invited','shooting','review'))
    or (action = 'remove_print' and b.state = 'completed' and is_host) then
    update miyori_cloud.booth_sessions set state = 'cancelled', print_id = null where id = session;
    update miyori_cloud.photos p set status = 'removed',purge_after = clock_timestamp() + interval '5 minutes'
      where p.booth_id = session and p.status in ('reserved','ready');
  else return 'unavailable';
  end if;
  update miyori_cloud.booth_sessions set revision = revision + 1 where id = session;
  perform miyori_cloud.booth_signal(room);
  return 'applied';
end;
$$;

create function public.miyori_v3_booth_reserve(
  room uuid, session uuid, operation uuid, version smallint, expected integer, slot smallint,
  digest text, bytes integer
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); b miyori_cloud.booth_sessions; p miyori_cloud.photos; used bigint; limit_bytes bigint;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  select * into b from miyori_cloud.booth_sessions s where s.id = session and s.couple_id = room;
  if not found then raise exception 'Photobooth session is unavailable' using errcode = '42501'; end if;
  if version is distinct from b.template_version then return jsonb_build_object('status','version'); end if;
  if operation is null or digest is null or digest !~ '^[0-9a-f]{64}$' or bytes is null
    or bytes not between 32 and 6000000 or slot is null or slot not between -1 and b.frame_count / 2 - 1
  then raise exception 'Invalid Photobooth photo' using errcode = '22023'; end if;
  select * into p from miyori_cloud.photos q where q.couple_id = room and q.request_id = operation;
  if found then
    if (p.booth_id,p.account_id,p.booth_slot,p.booth_base,p.sha256,p.expected_bytes)
      is distinct from (session,actor,slot,expected,digest,bytes)
    then raise exception 'Photobooth upload already used' using errcode = '23505'; end if;
    if p.status <> 'reserved' or p.expires_at > clock_timestamp() then
      return jsonb_build_object('status',p.status,'id',p.id,'path',miyori_cloud.photo_path(room,p.id));
    end if;
    return jsonb_build_object('status','expired');
  end if;
  if b.expires_at <= clock_timestamp() or b.state not in ('shooting','review') then
    return jsonb_build_object('status','unavailable');
  end if;
  if (slot = -1 and (b.state <> 'review' or b.host_id <> actor))
    or (slot >= 0 and b.host_id <> actor and not b.host_ready) then
    return jsonb_build_object('status','unavailable');
  end if;
  if expected is distinct from b.revision then return jsonb_build_object('status','conflict'); end if;
  if (select count(*) from miyori_cloud.photos q where q.booth_id = session and q.account_id = actor
       and (q.status = 'reserved' and q.expires_at > clock_timestamp()
         or q.created_at > statement_timestamp() - interval '1 minute')) >= 16 then
    return jsonb_build_object('status','busy');
  end if;
  select byte_limit into strict limit_bytes from miyori_cloud.storage_limits where plan = 'free';
  select coalesce(sum(q.size_bytes),0) into used from miyori_cloud.photos q where q.couple_id = room and q.status <> 'purged';
  if used + 6000000 > limit_bytes then return jsonb_build_object('status','quota'); end if;
  insert into miyori_cloud.photos(couple_id,account_id,request_id,sha256,caption,booth_id,booth_slot,booth_base,expected_bytes)
    values(room,actor,operation,digest,'',session,slot,expected,bytes) returning * into p;
  return jsonb_build_object('status','reserved','id',p.id,'path',miyori_cloud.photo_path(room,p.id));
end;
$$;

create function miyori_cloud.booth_asset_visible(b miyori_cloud.booth_sessions, p miyori_cloud.photos, actor uuid)
returns boolean language sql stable set search_path = '' as $$
  select p.status = 'ready' and (b.state = 'completed' and p.id = b.print_id
    or (b.state in ('shooting','review') and b.expires_at > statement_timestamp()
      and (p.account_id = actor or (p.booth_slot = -1 and p.id = b.print_id)
        or (p.booth_slot >= 0 and ((p.account_id = b.host_id and b.host_ready and b.mode <> 'Surprise Photobooth')
          or (b.host_ready and b.guest_ready))))));
$$;

create function miyori_cloud.booth_commit_photo(p miyori_cloud.photos)
returns boolean language plpgsql set search_path = '' as $$
declare b miyori_cloud.booth_sessions;
begin
  select * into strict b from miyori_cloud.booth_sessions where id = p.booth_id;
  if b.state not in ('shooting','review') or b.expires_at <= clock_timestamp()
    or p.booth_base <> b.revision or (p.booth_slot = -1 and b.state <> 'review')
  then
    update miyori_cloud.photos set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
      where id = p.id and status = 'reserved';
    return false;
  end if;
  update miyori_cloud.photos q set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where q.booth_id = b.id and q.status = 'ready'
      and (q.booth_slot = -1 or (q.account_id = p.account_id and q.booth_slot = p.booth_slot));
  update miyori_cloud.booth_sessions set
    revision = revision + 1,
    state = case when p.booth_slot = -1 then 'review' else 'shooting' end,
    host_ready = b.host_ready and (p.booth_slot = -1 or p.account_id <> b.host_id),
    guest_ready = b.guest_ready and (p.booth_slot = -1 or p.account_id = b.host_id),
    host_approved = false, guest_approved = false,
    print_id = case when p.booth_slot = -1 then p.id end
    where id = b.id;
  if p.booth_slot = -1 then
    perform miyori_cloud.notify_partner(b.couple_id,p.account_id,'booth_review',b.id,p.id);
  end if;
  return true;
end;
$$;

create function miyori_cloud.expire_booth_sessions() returns void
language plpgsql security definer set search_path = '' as $$
declare room uuid;
begin
  for room in select c.id from miyori_cloud.couples c where exists (
    select 1 from miyori_cloud.booth_sessions b where b.couple_id = c.id
      and b.state in ('invited','shooting','review') and b.expires_at <= statement_timestamp()
    ) order by c.id limit 30 for update skip locked
  loop
    with expired as (
      update miyori_cloud.booth_sessions b set state = 'expired', revision = revision + 1, print_id = null
      where b.couple_id = room and b.state in ('invited','shooting','review')
        and b.expires_at <= statement_timestamp()
      returning id
    )
    update miyori_cloud.photos p set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
      from expired e where p.booth_id = e.id and p.status in ('ready','reserved');
    perform miyori_cloud.booth_signal(room);
  end loop;
end;
$$;

create function miyori_cloud.booth_on_unpair() returns trigger
language plpgsql set search_path = '' as $$
begin
  update miyori_cloud.photos p set status = 'removed',
    purge_after = clock_timestamp() + case when b.state = 'completed' then interval '30 days' else interval '5 minutes' end
    from miyori_cloud.booth_sessions b
    where p.booth_id = b.id and p.couple_id = new.id and p.status in ('reserved','ready');
  update miyori_cloud.booth_sessions b set state = 'cancelled', revision = revision + 1, print_id = null
    where b.couple_id = new.id and b.state in ('invited','shooting','review');
  return new;
end;
$$;
create trigger miyori_booth_close after update of closed_at on miyori_cloud.couples
  for each row when (old.closed_at is null and new.closed_at is not null)
  execute function miyori_cloud.booth_on_unpair();

revoke all on function miyori_cloud.booth_signal(uuid),miyori_cloud.booth_status(miyori_cloud.booth_sessions,uuid),
  miyori_cloud.booth_asset_visible(miyori_cloud.booth_sessions,miyori_cloud.photos,uuid),
  miyori_cloud.booth_commit_photo(miyori_cloud.photos),miyori_cloud.expire_booth_sessions(),
  miyori_cloud.booth_on_unpair() from public,anon,authenticated;
revoke all on function public.miyori_v3_booth_create(uuid,uuid,smallint,smallint,smallint,text,text,timestamptz),
  public.miyori_v3_booth_list(uuid,timestamptz,uuid),public.miyori_v3_booth_view(uuid,uuid),
  public.miyori_v3_booth_reserve(uuid,uuid,uuid,smallint,integer,smallint,text,integer),
  public.miyori_v3_booth_action(uuid,uuid,smallint,integer,text,uuid) from public,anon,authenticated;
grant execute on function public.miyori_v3_booth_create(uuid,uuid,smallint,smallint,smallint,text,text,timestamptz),
  public.miyori_v3_booth_list(uuid,timestamptz,uuid),public.miyori_v3_booth_view(uuid,uuid),
  public.miyori_v3_booth_reserve(uuid,uuid,uuid,smallint,integer,smallint,text,integer),
  public.miyori_v3_booth_action(uuid,uuid,smallint,integer,text,uuid) to authenticated;

create or replace function miyori_cloud.photo_access(object_name text, uploading boolean)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null or public.miyori_v3_session_needs_factor() or not public.miyori_v3_session_active() or object_name is null
     or object_name !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.jpg$' then
    return false;
  end if;
  return exists (
    select 1 from miyori_cloud.photos p
    join miyori_cloud.couples c on c.id = p.couple_id and c.closed_at is null
    left join miyori_cloud.booth_sessions b on b.id = p.booth_id
    join miyori_cloud.members m on m.couple_id = c.id and m.account_id = actor and m.left_at is null
    where p.id = substring(object_name from 38 for 36)::uuid
      and miyori_cloud.photo_path(c.id,p.id) = object_name
      and case when uploading then p.account_id = actor and p.status = 'reserved' and p.expires_at > statement_timestamp()
          and (p.booth_id is null or (b.state in ('shooting','review') and b.expires_at > statement_timestamp()
             and b.revision = p.booth_base))
        when p.booth_id is null then p.status = 'ready'
        else miyori_cloud.booth_asset_visible(b,p,actor) end
  );
end;
$$;

create or replace function public.miyori_v3_photo_prepare(room uuid, operation uuid, digest text, description text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result miyori_cloud.photos; used bigint; capacity bigint;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_photo_couple(room, actor);
  if operation is null or digest is null or digest !~ '^[0-9a-f]{64}$'
     or description is null or char_length(description) > 160 then
    raise exception 'Invalid photo reservation' using errcode = '22023';
  end if;

  select * into result from miyori_cloud.photos where couple_id = room and request_id = operation;
  if found then
    if result.booth_id is not null or result.account_id is distinct from actor or result.sha256 <> digest or result.caption <> description then
      raise exception 'Photo operation already used' using errcode = '23505';
    end if;
    if result.status = 'reserved' and result.expires_at <= clock_timestamp() then
      return jsonb_build_object('status','expired');
    end if;
    return jsonb_build_object('status',result.status,'id',result.id,'path',miyori_cloud.photo_path(room,result.id));
  end if;

  select * into result from miyori_cloud.photos where couple_id = room and sha256 = digest
    and booth_id is null and status in ('reserved','ready');
  if found then
    if result.status = 'reserved' then
      return jsonb_build_object('status','busy');
    end if;
    return jsonb_build_object('status','ready','id',result.id);
  end if;

  select byte_limit into strict capacity from miyori_cloud.storage_limits where plan = 'free';
  select coalesce(sum(size_bytes), 0) into used from miyori_cloud.photos
    where couple_id = room and status != 'purged';
  if used + 6000000 > capacity then
    return jsonb_build_object('status','quota');
  end if;

  insert into miyori_cloud.photos(couple_id,account_id,request_id,sha256,caption)
    values(room,actor,operation,digest,description) returning * into result;
  return jsonb_build_object('status','reserved','id',result.id,'path',miyori_cloud.photo_path(room,result.id));
end;
$$;

create or replace function public.miyori_v3_photo_verification_claim(room uuid, photo uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result miyori_cloud.photos;
begin
  perform miyori_cloud.assert_photo_couple(room,actor);
  select * into result from miyori_cloud.photos where id = photo and couple_id = room and account_id = actor;
  if not found or result.status not in ('reserved','ready') then
    raise exception 'Photo is unavailable' using errcode = '42501';
  end if;
  if result.status = 'reserved' and result.expires_at <= clock_timestamp() then
    return jsonb_build_object('status','expired');
  end if;
  return jsonb_build_object('status',result.status,'path',miyori_cloud.photo_path(room,photo),'sha256',result.sha256,
    'max_edge',case when result.booth_slot = -1 then 4096 else 2048 end);
end;
$$;

create or replace function public.miyori_v3_photo_publish(room uuid, photo uuid, actor uuid, verified_size integer)
returns boolean language plpgsql security definer set search_path = '' as $$
declare result miyori_cloud.photos;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_photo_couple(room,actor);
  select * into result from miyori_cloud.photos where id = photo and couple_id = room and account_id = actor for update;
  if not found then return false; end if;
  if result.status = 'ready' then return true; end if;
  if result.status <> 'reserved' or result.expires_at <= clock_timestamp()
     or verified_size is null or verified_size not between 32 and 6000000
     or (result.booth_id is not null and result.expected_bytes <> verified_size)
     or not exists (
       select 1 from storage.objects
       where bucket_id = 'miyori-shared-photos' and name = miyori_cloud.photo_path(room,photo)
         and metadata->>'mimetype' = 'image/jpeg'
         and metadata->>'size' = verified_size::text
     ) then
    return false;
  end if;
  if result.booth_id is not null and not miyori_cloud.booth_commit_photo(result) then
    return false;
  end if;
  update miyori_cloud.photos set status = 'ready', size_bytes = verified_size, published_at = clock_timestamp()
    where id = photo;
  perform realtime.send('{}'::jsonb,'photos','miyori-v3:' || m.account_id::text,true)
    from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
  if result.booth_id is not null then perform miyori_cloud.booth_signal(room); end if;
  return true;
end;
$$;

create or replace function public.miyori_v3_photo_list(room uuid, before_time timestamptz default null, before_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); capacity bigint; used bigint; result jsonb;
begin
  perform miyori_cloud.assert_photo_couple(room,actor);
  if (before_time is null) <> (before_id is null) then
    raise exception 'Incomplete photo page cursor' using errcode = '22023';
  end if;
  select byte_limit into strict capacity from miyori_cloud.storage_limits where plan = 'free';
  select coalesce(sum(size_bytes), 0) into used from miyori_cloud.photos
    where couple_id = room and status != 'purged';
  select coalesce(jsonb_agg(to_jsonb(x) order by x.published_at desc, x.id desc), '[]'::jsonb) into result
    from (
      select id, caption, published_at, size_bytes, (account_id = actor) as mine
      from miyori_cloud.photos
      where couple_id = room and status = 'ready' and booth_id is null
        and (before_time is null or (published_at,id) < (before_time,before_id))
      order by published_at desc, id desc limit 25
    ) x;
  return jsonb_build_object('photos',result,'used',used,'limit',capacity);
end;
$$;

create or replace function public.miyori_v3_photo_remove(room uuid, photo uuid default null, operation uuid default null)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_photo_couple(room,actor);
  if (photo is null) = (operation is null) then
    raise exception 'Specify exactly one photo identifier' using errcode = '22023';
  end if;
  -- Cancelling an outbox operation never removes an already published photo.
  update miyori_cloud.photos set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where couple_id = room and account_id = actor and booth_id is null
      and ((photo is not null and id = photo and status = 'ready')
        or (operation is not null and request_id = operation and status = 'reserved'));
  if not found then return false; end if;
  perform realtime.send('{}'::jsonb,'photos','miyori-v3:' || m.account_id::text,true)
    from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
  return true;
end;
$$;
