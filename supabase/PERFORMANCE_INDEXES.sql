-- FitFreaker — performance indexes + pagination contract (2027-01-01)
-- =====================================================================
-- STATUS: NOT APPLIED. NOT TESTED against a live database (the central
-- schema 01_schema.sql is not in this repo; column names below are the
-- ones referenced by SECURITY_RLS_HARDENING.sql). Every statement is
-- guarded: it no-ops when the table/column does not exist, and
-- CREATE INDEX IF NOT EXISTS makes re-runs idempotent. Additive only —
-- no table, policy, or data change.
--
-- Apply in staging first, EXPLAIN the hot queries, then prod. On a
-- large live table prefer CREATE INDEX CONCURRENTLY (cannot run inside
-- a transaction block); these plain creates lock writes briefly, which
-- is fine pre-launch / small tables.
--
-- Why: RLS policies + list screens filter by owner/counterpart and
-- order newest-first. Without these, every such query seq-scans and
-- sorts; is_my_client()/policy subqueries do the same per row.
--
-- PAGINATION CONTRACT for the future Supabase data layer (lib has no
-- PostgREST queries yet — lib/core/supabase_client.dart is unwired):
--  * Keyset (cursor), not offset, for messages / bookings / reviews /
--    sessions / ticket_messages:
--      .select('id,created_at,...')            -- never select('*')
--      .eq('conversation_id', id)
--      .order('created_at', ascending: false).order('id', ascending: false)
--      .lt('created_at', cursorTs)             -- + id tiebreak filter
--      .limit(50)
--    Offset (.range(from,to)) re-scans skipped rows and shifts under
--    inserts; keep it only for small admin tables.
--  * Always .limit() list queries (trainers 50, reviews 20,
--    messages 50, bookings/sessions 50). PostgREST default cap is not
--    a pagination strategy.
--  * Avoid count: 'exact' on hot paths (full count per page); use
--    count: 'estimated'/'planned' or fetch limit+1 for hasMore.
--  * Trainer browse: filter approval_status='approved' server-side
--    (index below), select card columns only — never base_location
--    (revoked) or full profile rows for a list.
--  * Realtime: subscribe per conversation_id / account_id filter,
--    never whole-table; presence is one row per account (PK lookup).
--  * Storage lists: paginate with limit/offset on the API and prefer
--    signed-URL batches over per-file calls.

do $$
declare
  spec text[];
  specs text[][] := array[
    -- table, index name, columns (comma list, no spaces)
    ['profiles', 'idx_profiles_account', 'account_id'],
    ['trainer_profiles', 'idx_trainer_profiles_account', 'account_id'],
    ['trainer_profiles', 'idx_trainer_profiles_browse', 'approval_status,rating'],
    ['bookings', 'idx_bookings_user_created', 'user_id,created_at'],
    ['bookings', 'idx_bookings_trainer_created', 'trainer_id,created_at'],
    ['bookings', 'idx_bookings_enrollment', 'enrollment_id'],
    ['conversations', 'idx_conversations_user', 'user_id'],
    ['conversations', 'idx_conversations_trainer', 'trainer_id'],
    ['messages', 'idx_messages_conversation_created', 'conversation_id,created_at,id'],
    ['messages', 'idx_messages_sender', 'sender_id'],
    ['reviews', 'idx_reviews_trainer_created', 'trainer_id,created_at'],
    ['reviews', 'idx_reviews_user', 'user_id'],
    ['transformations', 'idx_transformations_trainer', 'trainer_id,consent,featured'],
    ['workout_sessions', 'idx_workout_sessions_user_created', 'user_id,created_at'],
    ['workout_session_exercises', 'idx_wsession_exercises_session', 'session_id'],
    ['tickets', 'idx_tickets_account_created', 'account_id,created_at'],
    ['tickets', 'idx_tickets_assigned', 'assigned_to'],
    ['ticket_messages', 'idx_ticket_messages_ticket_created', 'ticket_id,created_at,id'],
    ['presence', 'idx_presence_account', 'account_id'],
    ['gyms', 'idx_gyms_created_by', 'created_by'],
    ['trainer_availability', 'idx_trainer_availability_trainer', 'trainer_id'],
    ['trainer_pricing', 'idx_trainer_pricing_trainer', 'trainer_id']
  ];
  col text;
  ok boolean;
begin
  foreach spec slice 1 in array specs loop
    -- Skip unless table and every column exist (schema not in repo).
    ok := to_regclass('public.' || spec[1]) is not null;
    if ok then
      foreach col in array string_to_array(spec[3], ',') loop
        if not exists (
          select 1 from information_schema.columns
          where table_schema = 'public'
            and table_name = spec[1] and column_name = col
        ) then
          ok := false;
        end if;
      end loop;
    end if;
    if ok then
      execute format('create index if not exists %I on public.%I (%s)',
                     spec[2], spec[1], spec[3]);
    else
      raise notice 'skip %: table/column missing', spec[2];
    end if;
  end loop;
end $$;

-- After applying: analyze; then EXPLAIN (analyze, buffers) the trainer
-- browse, conversation history, and my-bookings queries in staging and
-- confirm Index Scan (not Seq Scan) before connecting the app.
