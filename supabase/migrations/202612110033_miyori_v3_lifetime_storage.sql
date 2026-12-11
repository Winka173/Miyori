-- Owner decision (2026-12-11): every Plus plan gets the same couple cloud
-- allowance. Lifetime used to hold 1 GB, less than the subscriptions, even
-- though it is the most expensive plan. Existing content is never touched;
-- this only raises the limit.
update miyori_cloud.storage_limits set byte_limit = 5000000000 where plan = 'lifetime';
