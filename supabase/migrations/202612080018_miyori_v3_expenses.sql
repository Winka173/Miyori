alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist','notes','playlist','expense'));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_playlist;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare currency text; amount text; places integer; day text;
begin
  if kind <> 'expense' then return miyori_cloud.valid_plan_or_playlist(payload,kind); end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or payload - array['title','amount','currency','date','category','payer','body'] <> '{}'::jsonb
    or exists(select 1 from unnest(array['title','amount','currency','date','category','payer','body']) key
      where jsonb_typeof(payload->key) is distinct from 'string')
    or length(payload->>'title') > 140 or trim(payload->>'title') = ''
    or length(payload->>'payer') > 100 or trim(payload->>'payer') = ''
    or length(payload->>'body') > 1000
    or payload->>'category' not in ('Food and drinks','Transport','Accommodation','Activities','Gifts','Other')
  then return false; end if;
  currency := payload->>'currency';
  amount := payload->>'amount';
  day := payload->>'date';
  places := case currency
    when 'VND' then 0 when 'JPY' then 0 when 'KRW' then 0 when 'KWD' then 3
    else 2 end;
  if currency not in ('VND','USD','EUR','GBP','JPY','KRW','THB','SGD','AUD','CAD','CHF',
    'CNY','HKD','IDR','INR','MYR','NZD','PHP','TWD','KWD')
    or day !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    or (case places
      when 0 then amount !~ '^(0|[1-9][0-9]{0,10})$'
      when 3 then amount !~ '^(0|[1-9][0-9]{0,10})\.[0-9]{3}$'
      else amount !~ '^(0|[1-9][0-9]{0,10})\.[0-9]{2}$'
    end)
  then return false; end if;
  return amount::numeric > 0 and day::date between date '1900-01-01' and date '2200-12-31';
exception when datetime_field_overflow or invalid_datetime_format then
  return false;
end;
$$;

revoke all on function miyori_cloud.valid_plan(jsonb,text) from public,anon,authenticated;
