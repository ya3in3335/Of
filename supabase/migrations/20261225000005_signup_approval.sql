-- OUTIFOR — self sign-up with administrator approval.
--
-- Anyone may create an account with their email. The account is created
-- "pending": RLS already refuses every row to a profile that is not active, so
-- a pending account sees nothing at all until an administrator approves it.
-- Approving sets the role and activates the account; rejecting leaves it
-- inactive for good. Nothing here widens what an approved employee can read.

-- ---------------------------------------------------------------------------
-- profiles.approval_status
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column if not exists approval_status text not null default 'pending';

-- Every profile that exists today was created by an administrator.
update public.profiles set approval_status = 'approved' where approval_status = 'pending';

alter table public.profiles drop constraint if exists profiles_approval_status_check;
alter table public.profiles
  add constraint profiles_approval_status_check
  check (approval_status in ('pending', 'approved', 'rejected'));

create index if not exists profiles_pending_idx
  on public.profiles (created_at) where approval_status = 'pending';

comment on column public.profiles.approval_status is
  'pending until an administrator reviews a self sign-up; accounts created by an administrator start approved.';

-- An administrator keeps full control of the account afterwards: approval is
-- the gate at the door, is_active stays the switch.
alter table public.app_settings
  add column if not exists admin_contact_email text
  check (admin_contact_email is null or admin_contact_email ~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$');

comment on column public.app_settings.admin_contact_email is
  'Shown to someone waiting for approval, so they know who to ask.';

-- ---------------------------------------------------------------------------
-- The sign-up trigger has to know which accounts skip the queue
-- ---------------------------------------------------------------------------

create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  meta      jsonb := coalesce(new.raw_app_meta_data, '{}'::jsonb);
  umeta     jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_username text;
  v_role     text;
  v_provisioned boolean;
begin
  v_username := lower(coalesce(nullif(meta ->> 'username', ''), split_part(coalesce(new.email, new.id::text), '@', 1)));
  v_username := regexp_replace(v_username, '[^a-z0-9._-]', '', 'g');
  if char_length(v_username) < 3 then
    v_username := 'user' || substr(replace(new.id::text, '-', ''), 1, 8);
  end if;
  -- Avoid unique violations on an imported or legacy account
  if exists (select 1 from public.profiles where lower(username) = v_username) then
    v_username := left(v_username, 23) || '-' || substr(replace(new.id::text, '-', ''), 1, 8);
  end if;

  v_role := case when meta ->> 'role' = 'admin' then 'admin' else 'employee' end;
  -- Only an administrator (through the Edge Function) or a migration can set
  -- this flag, so a self sign-up can never arrive pre-approved.
  v_provisioned := coalesce((meta ->> 'outifor_provisioned')::boolean, false);

  insert into public.profiles (id, full_name, username, role, is_active, created_by, approval_status)
  values (
    new.id,
    coalesce(nullif(btrim(umeta ->> 'full_name'), ''), nullif(btrim(meta ->> 'full_name'), ''), v_username),
    v_username,
    v_role,
    v_provisioned,
    nullif(meta ->> 'created_by', '')::uuid,
    case when v_provisioned then 'approved' else 'pending' end
  );
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- What someone waiting for approval is allowed to read: their own status
-- ---------------------------------------------------------------------------

create or replace function public.my_account_status()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'approval_status', p.approval_status,
    'is_active',       p.is_active,
    'full_name',       p.full_name,
    'username',        p.username,
    'role',            p.role,
    'created_at',      p.created_at,
    'admin_contact_email', (select s.admin_contact_email from public.app_settings s where s.id = 1)
  )
  from public.profiles p
  where p.id = auth.uid();
$$;

comment on function public.my_account_status() is
  'The caller''s own approval state. The only thing a pending account can read.';

-- ---------------------------------------------------------------------------
-- The administrator's side of the queue
-- ---------------------------------------------------------------------------

create or replace function public.admin_pending_signups()
returns setof public.profiles
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.assert_active_admin();
  return query
    select * from public.profiles
    where approval_status = 'pending'
    order by created_at;
end;
$$;

-- Approve (with the role the administrator chooses) or reject. Runs as the
-- function owner, which the profile guard treats as privileged, but the guard
-- still refuses to leave the directory without an active administrator.
create or replace function public.admin_review_signup(
  p_user    uuid,
  p_approve boolean,
  p_role    text default 'employee'
)
returns setof public.profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_role  text;
begin
  perform public.assert_active_admin();

  if p_user = v_actor then
    raise exception 'You cannot review your own account' using errcode = '42501';
  end if;

  if not exists (select 1 from public.profiles where id = p_user and approval_status = 'pending') then
    raise exception 'No account is waiting for review with that id' using errcode = 'P0002';
  end if;

  v_role := case when p_role = 'admin' then 'admin' else 'employee' end;

  if p_approve then
    update public.profiles
       set approval_status = 'approved',
           is_active       = true,
           role            = v_role
     where id = p_user;

    insert into public.activity_logs (actor_id, action, target_profile_id, details)
    values (v_actor, 'signup_approved', p_user, jsonb_build_object('role', v_role));
  else
    update public.profiles
       set approval_status = 'rejected',
           is_active       = false
     where id = p_user;

    insert into public.activity_logs (actor_id, action, target_profile_id, details)
    values (v_actor, 'signup_rejected', p_user, '{}'::jsonb);
  end if;

  return query select * from public.profiles where id = p_user;
end;
$$;

-- ---------------------------------------------------------------------------
-- Activity log: two new actions
-- ---------------------------------------------------------------------------

alter table public.activity_logs drop constraint if exists activity_logs_action_check;
alter table public.activity_logs
  add constraint activity_logs_action_check
  check (action in (
    'customer_created', 'customer_updated', 'customer_location_updated',
    'customer_archived', 'customer_restored', 'customer_deleted',
    'customer_viewed', 'customer_called', 'customer_whatsapp', 'customer_navigated',
    'employee_created', 'employee_activated', 'employee_deactivated',
    'employee_password_reset', 'employee_updated',
    'signup_approved', 'signup_rejected',
    'duplicate_dismissed', 'settings_updated'));

-- ---------------------------------------------------------------------------
-- Statistics: what is missing on the active customers, and the waiting queue
-- ---------------------------------------------------------------------------

create or replace function public.admin_dashboard_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result jsonb;
begin
  perform public.assert_active_admin();
  select jsonb_build_object(
    'customers_total',     (select count(*) from public.customers),
    'customers_active',    (select count(*) from public.customers where status = 'active'),
    'customers_archived',  (select count(*) from public.customers where status = 'archived'),
    'customers_last_7d',   (select count(*) from public.customers where created_at > now() - interval '7 days'),
    'customers_last_30d',  (select count(*) from public.customers where created_at > now() - interval '30 days'),
    'customers_no_location', (select count(*) from public.customers where latitude is null and status = 'active'),
    -- The phone is mandatory on a customer, the WhatsApp number is not: this
    -- is the count the WhatsApp button cannot reach.
    'customers_no_whatsapp', (select count(*) from public.customers where whatsapp_phone is null and status = 'active'),
    'employees_total',     (select count(*) from public.profiles where role = 'employee'),
    'employees_active',    (select count(*) from public.profiles where role = 'employee' and is_active),
    'signups_pending',     (select count(*) from public.profiles where approval_status = 'pending')
  ) into result;
  return result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

grant execute on function public.my_account_status() to authenticated;
grant execute on function public.admin_pending_signups() to authenticated;
grant execute on function public.admin_review_signup(uuid, boolean, text) to authenticated;

revoke execute on function public.my_account_status() from anon;
revoke execute on function public.admin_pending_signups() from anon;
revoke execute on function public.admin_review_signup(uuid, boolean, text) from anon;
revoke execute on function public.handle_new_auth_user() from authenticated, anon;
