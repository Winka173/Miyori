# Provision admin access

Apply migration `202612120043` before provisioning. Use a dedicated account for each admin.

1. The admin enrolls and verifies a TOTP authenticator in Miyori under **Our cloud space → Two-step verification**.
2. As the database owner, confirm the account UUID and the intended authenticator with the admin. Run this query in the SQL editor or `psql` to identify the verified factor UUID by its label and enrollment time.

   ```sql
   select id, friendly_name, created_at
   from auth.mfa_factors
   where user_id = '<account_uuid>'::uuid and factor_type = 'totp' and status = 'verified';
   ```

3. As the database owner, use the confirmed factor UUID to grant `viewer` access. Use `operator` for admins who need to manage jobs and feature flags. Run the same statement to bind an existing grant or approve a replacement authenticator.

   ```sql
   insert into miyori_cloud.admins (account_id, role, totp_factor_id)
   values ('<account_uuid>', 'viewer', '<verified_factor_uuid>')
   on conflict (account_id) do update
     set role = excluded.role, totp_factor_id = excluded.totp_factor_id, granted_at = now();
   ```

4. The admin signs in to the operations page with an email code and selects the approved authenticator. Admin access requires an active `aal2` session that used that factor within the last 12 hours.

Existing grants stay inactive until the owner binds them to a verified factor. Removing the approved authenticator ends admin access. To revoke the grant itself, delete the account's row from `miyori_cloud.admins`.
