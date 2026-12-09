alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist','notes','playlist','expense',
    'first_moment','coupon','partner_care','passport','virtual_gift'));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_care;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
begin
  if kind <> 'virtual_gift' then
    return miyori_cloud.valid_plan_or_care(payload,kind);
  end if;
  return coalesce(jsonb_typeof(payload) = 'object'
    and payload - array['title','artwork','body'] = '{}'::jsonb
    and payload->>'title' = 'Virtual gift'
    and payload->>'artwork' in ('Bouquet','Stitched heart','Little teddy','Pressed flower card')
    and jsonb_typeof(payload->'body') = 'string'
    and length(payload->>'body') <= 280, false);
end;
$$;

create function miyori_cloud.virtual_gift_sender_only() returns trigger
language plpgsql set search_path = '' as $$
begin
  if auth.uid() is distinct from new.account_id or
    (select count(*) from miyori_cloud.members where couple_id = new.couple_id and left_at is null) <> 2
  then raise exception 'Only the paired sender can change this gift' using errcode = '42501'; end if;
  if tg_op = 'UPDATE' and (old.deleted or not new.deleted) then
    raise exception 'Sent gifts cannot be changed' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger miyori_virtual_gift_sender_only after insert or update on miyori_cloud.records
  for each row when (new.kind = 'virtual_gift') execute function miyori_cloud.virtual_gift_sender_only();

revoke all on function miyori_cloud.valid_plan(jsonb,text), miyori_cloud.virtual_gift_sender_only()
from public,anon,authenticated;
