-- FitFreaker — RLS security hardening (2027-01-01 audit)
-- =====================================================
-- STATUS: NOT APPLIED. NOT TESTED against a live database.
-- Run ONLY in staging first, after central-db 01_schema.sql +
-- 02_rls_policies.sql (+ 04_storage.sql), then pen-test cross-account
-- access (user A vs user B, trainer vs non-client, anon) before prod.
-- Wrapped in a transaction: if a table/policy name differs it fails
-- and rolls back instead of half-applying.
--
-- Fixes vs 02_rls_policies.sql found in audit:
--  * accounts: owner could UPDATE own role/status -> admin (critical)
--  * trainer_profiles: trainer could self-approve / set own rating
--  * profiles: approved trainer's FULL profile (dob/weight/gym) was
--    readable by anyone, incl. anon; trainer base_location public
--  * bookings: client could insert confirmed/any-price bookings and
--    parties could rewrite price/status
--  * reviews/messages/transformations/tickets: counterpart could
--    rewrite the other party's content; consent could be forged
--  * workout_session_exercises: trainer had FOR ALL on client data
--  * foods: any trainer could edit/delete the whole catalogue
--  * gyms: any authenticated user could insert; presence: everyone
--    could read everyone's online/typing/last-seen
--  * storage: policies were commented out; buckets had no size/MIME
--  * v_admin_kpis view bypassed RLS for anyone with SELECT grant
--  * helper functions had mutable search_path
begin;

-- ---------- identity helpers: pin search_path ----------
alter function my_account_id() set search_path = public, pg_temp;
alter function my_role() set search_path = public, pg_temp;
alter function is_admin() set search_path = public, pg_temp;
alter function is_staff() set search_path = public, pg_temp;
alter function is_my_client(uuid) set search_path = public, pg_temp;

-- ---------- force RLS + anon least privilege ----------
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon', t);
  end loop;
end $$;
-- Public catalogue browse only (rows still filtered by RLS policies).
grant select on coach_categories, packages, trainer_pricing,
  trainer_profiles, transformations, reviews, trainer_availability, gyms
  to anon;
-- Exact trainer location is never public (service_area text is).
revoke select (base_location) on trainer_profiles from anon, authenticated;
-- Admin KPI view must not be reachable by app roles.
revoke all on v_admin_kpis from anon, authenticated;

-- ---------- accounts: freeze identity columns ----------
create or replace function ff_freeze_account_identity() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') = 'service_role' or is_admin() then
    return new;
  end if;
  if new.role is distinct from old.role
     or new.status is distinct from old.status
     or new.phone is distinct from old.phone
     or new.email is distinct from old.email
     or new.auth_user_id is distinct from old.auth_user_id then
    raise exception 'identity fields are server-managed';
  end if;
  return new;
end $$;
drop trigger if exists trg_freeze_account_identity on accounts;
create trigger trg_freeze_account_identity before update on accounts
  for each row execute function ff_freeze_account_identity();

-- ---------- trainer_profiles: no self-approval / fake rating ----------
create or replace function ff_freeze_trainer_trust() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') = 'service_role' or is_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.approval_status := 'pending';
    new.rating := null;
    new.reviews_count := 0;
    new.is_test := false;
    return new;
  end if;
  if new.approval_status is distinct from old.approval_status
     or new.rating is distinct from old.rating
     or new.reviews_count is distinct from old.reviews_count
     or new.is_test is distinct from old.is_test
     or new.account_id is distinct from old.account_id then
    raise exception 'approval/rating fields are server-managed';
  end if;
  return new;
end $$;
drop trigger if exists trg_freeze_trainer_trust on trainer_profiles;
create trigger trg_freeze_trainer_trust before insert or update on trainer_profiles
  for each row execute function ff_freeze_trainer_trust();

-- ---------- profiles: remove public full-profile leak ----------
drop policy if exists prof_read on profiles;
create policy prof_read on profiles for select
  using (account_id = my_account_id() or is_my_client(account_id) or is_staff());

-- ---------- bookings: server-priced, no confirmed-by-client ----------
drop policy if exists booking_insert on bookings;
create policy booking_insert on bookings for insert
  with check (user_id = my_account_id() and status = 'pending'
              and coalesce(price_paise, 0) >= 0
              and coalesce(travel_fee_paise, 0) >= 0);
create or replace function ff_freeze_booking_money() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') = 'service_role' or is_admin() then
    return new;
  end if;
  if new.user_id is distinct from old.user_id
     or new.trainer_id is distinct from old.trainer_id
     or new.enrollment_id is distinct from old.enrollment_id
     or new.price_paise is distinct from old.price_paise
     or new.travel_fee_paise is distinct from old.travel_fee_paise
     or new.discount_paise is distinct from old.discount_paise then
    raise exception 'booking parties/price are server-managed';
  end if;
  -- Clients/trainers may request/cancel; confirmation is server-side
  -- (payment webhook / trainer accept flow via Edge Function).
  if new.status = 'confirmed' and old.status <> 'confirmed' then
    raise exception 'booking confirmation is server-managed';
  end if;
  return new;
end $$;
drop trigger if exists trg_freeze_booking_money on bookings;
create trigger trg_freeze_booking_money before update on bookings
  for each row execute function ff_freeze_booking_money();

-- ---------- catalogue writes: admin only ----------
drop policy if exists foods_admin on foods;
create policy foods_admin on foods for all using (is_admin()) with check (is_admin());
drop policy if exists gyms_write on gyms;
create policy gyms_write on gyms for insert
  with check (my_role() in ('trainer', 'admin', 'support')
              and created_by = my_account_id()
              and char_length(name) between 2 and 120
              and char_length(coalesce(address, '')) <= 300);

-- ---------- trainer read-only on client session exercises ----------
drop policy if exists wsession_ex on workout_session_exercises;
create policy wsession_ex_own on workout_session_exercises for all
  using (exists (select 1 from workout_sessions s
                 where s.id = session_id and s.user_id = my_account_id()))
  with check (exists (select 1 from workout_sessions s
                      where s.id = session_id and s.user_id = my_account_id()));
create policy wsession_ex_trainer_read on workout_session_exercises for select
  using (exists (select 1 from workout_sessions s
                 where s.id = session_id and is_my_client(s.user_id))
         or is_staff());

-- ---------- transformations: consent is not trainer-forgeable ----------
create or replace function ff_freeze_transformation_consent() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') = 'service_role' or is_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.consent := false;   -- set true only via client consent flow (server)
    new.featured := false;
    return new;
  end if;
  if new.consent is distinct from old.consent
     or new.featured is distinct from old.featured
     or new.trainer_id is distinct from old.trainer_id then
    raise exception 'consent/featured are server-managed';
  end if;
  return new;
end $$;
drop trigger if exists trg_freeze_transformation_consent on transformations;
create trigger trg_freeze_transformation_consent before insert or update on transformations
  for each row execute function ff_freeze_transformation_consent();

-- ---------- reviews: trainer may reply, never rewrite ----------
create or replace function ff_freeze_review() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') = 'service_role' or is_staff() then
    return new;
  end if;
  if new.user_id is distinct from old.user_id
     or new.trainer_id is distinct from old.trainer_id
     or new.rating is distinct from old.rating
     or new.body is distinct from old.body
     or new.status is distinct from old.status
     or new.featured is distinct from old.featured then
    raise exception 'review content is author/staff-managed';
  end if;
  return new;
end $$;
drop trigger if exists trg_freeze_review on reviews;
create trigger trg_freeze_review before update on reviews
  for each row execute function ff_freeze_review();

-- ---------- messages: read receipts only, no body/sender rewrite ----------
create or replace function ff_freeze_message() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') = 'service_role' or is_staff() then
    return new;
  end if;
  if new.conversation_id is distinct from old.conversation_id
     or new.sender_id is distinct from old.sender_id
     or new.body is distinct from old.body
     or new.attachment_storage_path is distinct from old.attachment_storage_path then
    raise exception 'messages are immutable';
  end if;
  return new;
end $$;
drop trigger if exists trg_freeze_message on messages;
create trigger trg_freeze_message before update on messages
  for each row execute function ff_freeze_message();

-- ---------- presence: parties/staff only ----------
drop policy if exists presence_read on presence;
create policy presence_read on presence for select
  using (account_id = my_account_id() or is_staff()
         or exists (select 1 from conversations c
                    where (c.user_id = presence.account_id and c.trainer_id = my_account_id())
                       or (c.trainer_id = presence.account_id and c.user_id = my_account_id())));

-- ---------- tickets: owner cannot self-assign / close as staff ----------
create or replace function ff_freeze_ticket() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') = 'service_role' or is_staff() then
    return new;
  end if;
  if new.account_id is distinct from old.account_id
     or new.assigned_to is distinct from old.assigned_to
     or new.priority is distinct from old.priority
     or new.code is distinct from old.code then
    raise exception 'ticket routing fields are staff-managed';
  end if;
  return new;
end $$;
drop trigger if exists trg_freeze_ticket on tickets;
create trigger trg_freeze_ticket before update on tickets
  for each row execute function ff_freeze_ticket();
-- Ticket messages: sender must be the caller (no spoofed staff replies).
drop policy if exists ticket_msg_insert on ticket_messages;
create policy ticket_msg_insert on ticket_messages for insert
  with check (sender_id = my_account_id()
              and (is_staff()
                   or (internal_note = false
                       and exists (select 1 from tickets t
                                   where t.id = ticket_id
                                     and t.account_id = my_account_id()))));

-- ---------- storage: size/MIME limits + own-folder policies ----------
-- Requires 04_storage.sql buckets. Private buckets stay private;
-- signed URLs must be minted server-side after an ownership check.
update storage.buckets set file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
  where id in ('avatars', 'meal-photos', 'progress-photos', 'transformations');
update storage.buckets set file_size_limit = 52428800,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp',
                             'image/gif', 'video/mp4']
  where id in ('workout-previews', 'chat-attachments');
update storage.buckets set file_size_limit = 10485760,
  allowed_mime_types = array['application/pdf', 'image/jpeg', 'image/png']
  where id in ('trainer-docs');

drop policy if exists ff_storage_own_insert on storage.objects;
create policy ff_storage_own_insert on storage.objects for insert to authenticated
  with check ((storage.foldername(name))[1] = my_account_id()::text);
drop policy if exists ff_storage_own_update on storage.objects;
create policy ff_storage_own_update on storage.objects for update to authenticated
  using ((storage.foldername(name))[1] = my_account_id()::text)
  with check ((storage.foldername(name))[1] = my_account_id()::text);
drop policy if exists ff_storage_own_delete on storage.objects;
create policy ff_storage_own_delete on storage.objects for delete to authenticated
  using ((storage.foldername(name))[1] = my_account_id()::text);
drop policy if exists ff_storage_private_read on storage.objects;
create policy ff_storage_private_read on storage.objects for select to authenticated
  using (bucket_id in ('meal-photos', 'progress-photos', 'trainer-docs', 'chat-attachments')
         and ((storage.foldername(name))[1] = my_account_id()::text
              or is_staff()
              or ((storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
                  and is_my_client((storage.foldername(name))[1]::uuid))));

commit;

-- STILL MISSING BY DESIGN (do not improvise in prod):
--  * medical_reports / medications / health-sharing tables: health
--    data needs an explicit opt-in sharing model (private by default,
--    hired trainer read-only in-app, revocable) before any server
--    table exists. Until then it stays local + Edge Function only.
--  * Rate limiting / OTP abuse: Firebase + Edge Function counters in
--    Postgres (in-isolate limiters are best-effort only).
--  * Audit triggers for admin/staff reads of health/financial data.
