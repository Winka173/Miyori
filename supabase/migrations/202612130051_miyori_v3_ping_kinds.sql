-- Love Ping notices name two special pings so the push can say what they are:
-- a heartbeat (note 'heartbeat') and a Thumb kiss invitation (note 'thumbkiss').
-- Only these fixed labels reach the push payload, never the note text.
create or replace function miyori_cloud.notice_fill() returns trigger
language plpgsql set search_path = '' as $$
declare cat text; needs boolean; rk text; rcat text; ping_note text;
begin
  select k.category, k.needs_record into cat, needs from miyori_cloud.notice_kinds k where k.kind = new.kind;
  -- Kinds added by later migrations without a registry row count as shared.
  cat := coalesce(cat, 'shared');
  if needs is not null and needs <> (new.record_id is not null) then
    raise exception 'Invalid notice' using errcode = '22023';
  end if;
  if new.kind = 'love_ping' and new.record_id is not null then
    select p.note into ping_note from miyori_cloud.love_pings p
      where p.couple_id = new.couple_id and p.id = new.record_id;
    if ping_note in ('heartbeat', 'thumbkiss') then new.record_kind := ping_note; end if;
  end if;
  if new.kind in ('plan_added', 'plan_changed', 'plan_removed') then
    select r.kind, k.notice_category into rk, rcat from miyori_cloud.records r
      join miyori_cloud.record_kinds k on k.kind = r.kind
      where r.couple_id = new.couple_id and r.id = new.record_id;
    new.record_kind := rk;
    cat := coalesce(rcat, cat);
    if new.kind = 'plan_changed' and exists (
      select 1 from miyori_cloud.notifications n
      where n.account_id = new.account_id and n.couple_id = new.couple_id and n.record_id = new.record_id
        and n.kind in ('plan_added', 'plan_changed') and n.read_at is null
        and n.created_at > statement_timestamp() - interval '10 minutes'
    ) then
      return null;
    end if;
  end if;
  new.category := cat;
  return new;
end;
$$;
