-- Rapportino ore: schema Supabase
-- Ogni utente vede e modifica solo le proprie ore; gli amministratori vedono e modificano tutto.
-- I nuovi iscritti restano "in attesa" finché un amministratore non li approva.

-- ---------- Profili ----------
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  nome        text not null default '',
  email       text not null default '',
  approved    boolean not null default false,
  is_admin    boolean not null default false,
  created_at  timestamptz not null default now()
);

-- Funzioni di controllo (security definer: leggono profiles senza ricadere nelle policy)
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false)
$$;

create or replace function public.is_approved() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select approved or is_admin from public.profiles where id = auth.uid()), false)
$$;

-- Profilo creato in automatico alla registrazione
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- Il primo che si registra diventa amministratore (e approvato); gli altri restano in attesa
  insert into public.profiles (id, nome, email, approved, is_admin)
  select new.id, coalesce(new.raw_user_meta_data->>'nome', ''), coalesce(new.email, ''),
         not exists (select 1 from public.profiles where is_admin),
         not exists (select 1 from public.profiles where is_admin)
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

alter table public.profiles enable row level security;

drop policy if exists "profili: leggi il tuo o tutti se admin" on public.profiles;
create policy "profili: leggi il tuo o tutti se admin" on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_admin());

drop policy if exists "profili: modifica il tuo o tutti se admin" on public.profiles;
create policy "profili: modifica il tuo o tutti se admin" on public.profiles
  for update to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());

-- Un utente normale può cambiare solo il proprio nome, non approvarsi né diventare admin
create or replace function public.protect_profile_flags() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- auth.uid() è vuoto quando lavori dal pannello Supabase: lì è tutto permesso
  if auth.uid() is not null and not public.is_admin() then
    new.approved := old.approved;
    new.is_admin := old.is_admin;
    new.email    := old.email;
  end if;
  -- nessuno toglie l'admin a se stesso per sbaglio (resterebbe senza amministratori)
  if old.id = auth.uid() and old.is_admin and not new.is_admin then
    new.is_admin := true;
  end if;
  return new;
end $$;

drop trigger if exists protect_profile_flags on public.profiles;
create trigger protect_profile_flags
  before update on public.profiles
  for each row execute function public.protect_profile_flags();

-- ---------- Attività ----------
create table if not exists public.entries (
  id          text primary key,
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  date        date not null,
  client      text not null default '',
  cat         text not null default 'Altro',
  start_time  text not null default '',
  end_time    text not null default '',
  pause       integer not null default 0 check (pause >= 0),
  hours       numeric(6,4) not null check (hours > 0 and hours <= 24),
  descr       text not null default '',
  lat         double precision,
  lon         double precision,
  acc         integer,
  deleted     boolean not null default false,
  updated_at  timestamptz not null default now(),
  created_at  timestamptz not null default now()
);

create index if not exists entries_user_date on public.entries (user_id, date);
create index if not exists entries_date on public.entries (date);

alter table public.entries enable row level security;

drop policy if exists "ore: leggi le tue o tutte se admin" on public.entries;
create policy "ore: leggi le tue o tutte se admin" on public.entries
  for select to authenticated
  using (user_id = auth.uid() or public.is_admin());

drop policy if exists "ore: inserisci le tue se approvato" on public.entries;
create policy "ore: inserisci le tue se approvato" on public.entries
  for insert to authenticated
  with check ((user_id = auth.uid() and public.is_approved()) or public.is_admin());

drop policy if exists "ore: modifica le tue se approvato o tutte se admin" on public.entries;
create policy "ore: modifica le tue se approvato o tutte se admin" on public.entries
  for update to authenticated
  using ((user_id = auth.uid() and public.is_approved()) or public.is_admin())
  with check ((user_id = auth.uid() and public.is_approved()) or public.is_admin());

drop policy if exists "ore: elimina le tue se approvato o tutte se admin" on public.entries;
create policy "ore: elimina le tue se approvato o tutte se admin" on public.entries
  for delete to authenticated
  using ((user_id = auth.uid() and public.is_approved()) or public.is_admin());

-- L'ora di aggiornamento la mette il server; un utente normale non può spostare un'attività a un altro
create or replace function public.entries_before_write() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := now();
  if tg_op = 'UPDATE' and auth.uid() is not null and not public.is_admin() then
    new.user_id := old.user_id;
  end if;
  return new;
end $$;

drop trigger if exists entries_before_write on public.entries;
create trigger entries_before_write
  before insert or update on public.entries
  for each row execute function public.entries_before_write();

-- Accesso alle tabelle: solo utenti con login (i permessi riga per riga li fanno le policy sopra)
revoke all on public.profiles, public.entries from anon;
grant select, update on public.profiles to authenticated;
grant select, insert, update, delete on public.entries to authenticated;

-- Le funzioni di controllo non servono agli utenti anonimi
revoke execute on function public.is_admin() from anon, public;
revoke execute on function public.is_approved() from anon, public;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_approved() to authenticated;
revoke execute on function public.handle_new_user() from anon, authenticated, public;
revoke execute on function public.protect_profile_flags() from anon, authenticated, public;
revoke execute on function public.entries_before_write() from anon, authenticated, public;
