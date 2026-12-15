-- Hati: monthly payment reminders
-- Adds a repeat flag to payment_reminders so the iPhone app can store
-- "repeat every month" in Supabase (shared across devices) instead of only on-device.
--
-- Run this in the Supabase SQL editor (project gutqwimlrkkqrzyhaubi) or with psql.
-- Safe to re-run (idempotent).

alter table public.payment_reminders
  add column if not exists repeat_monthly boolean not null default false;

-- Existing table-level grants and RLS policies from
-- 20261111000004_payment_reminder_sync.sql already cover the new column for table owners
-- (the app PATCHes repeat_monthly directly through PostgREST as the signed-in user).
-- The existing save_payment_reminder_v3 RPC does not touch repeat_monthly, so the flag
-- is preserved when a reminder is saved, marked paid or undone.
--
-- Optional: verify
-- select id, title, due_date, repeat_monthly from public.payment_reminders order by due_date;
