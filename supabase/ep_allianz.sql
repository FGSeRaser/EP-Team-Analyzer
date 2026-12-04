-- E&P Team-Analyzer – Allianz: Beitritt per Code/QR, Kriegsauswertungen, Allianz-Chat
-- von FGSeRaser – https://github.com/FGSeRaser
--
-- Einmal im Supabase-SQL-Editor ausführen (Projekt von Mixmonster, eigene ep_-Tabellen).
-- Die App nutzt nur den öffentlichen (publishable) Schlüssel. Die Tabellen sind gesperrt (RLS ohne
-- Regeln) – lesen und schreiben geht nur über die Funktionen unten, und die prüfen jedes Mal
-- Spieler-ID + Geheimnis und die Allianz-Mitgliedschaft.

create extension if not exists pgcrypto with schema extensions;

-- ------------------------------------------------------------------ Tabellen
create table if not exists public.ep_spieler (
  id       uuid primary key default gen_random_uuid(),
  geheim   text not null,
  name     text not null default '',
  erstellt timestamptz not null default now(),
  gesehen  timestamptz not null default now()
);
create table if not exists public.ep_allianz (
  id       uuid primary key default gen_random_uuid(),
  name     text not null,
  code     text not null unique,          -- 8 Zeichen, zum Beitreten (auch im QR-Code)
  erstellt timestamptz not null default now()
);
create table if not exists public.ep_mitglied (
  spieler uuid primary key references public.ep_spieler(id) on delete cascade,
  allianz uuid not null references public.ep_allianz(id) on delete cascade,
  rang    text not null default 'mitglied',  -- anfuehrer | vize | mitglied
  seit    timestamptz not null default now()
);
create index if not exists ep_mitglied_allianz on public.ep_mitglied (allianz);
create table if not exists public.ep_krieg (
  id        bigserial primary key,
  allianz   uuid not null references public.ep_allianz(id) on delete cascade,
  daten     jsonb not null,               -- {datum, modus, angriffe, staerke_gegner, staerke_wir, spieler:[...]}
  von       uuid references public.ep_spieler(id) on delete set null,
  erstellt  timestamptz not null default now(),
  geaendert timestamptz not null default now()
);
create index if not exists ep_krieg_allianz on public.ep_krieg (allianz, id desc);
create table if not exists public.ep_chat (
  id      bigserial primary key,
  allianz uuid not null references public.ep_allianz(id) on delete cascade,
  von     uuid references public.ep_spieler(id) on delete set null,
  name    text not null,
  text    text not null,
  zeit    timestamptz not null default now()
);
create index if not exists ep_chat_allianz on public.ep_chat (allianz, id desc);

alter table public.ep_spieler  enable row level security;
alter table public.ep_allianz  enable row level security;
alter table public.ep_mitglied enable row level security;
alter table public.ep_krieg    enable row level security;
alter table public.ep_chat     enable row level security;

-- ------------------------------------------------------------------ Hilfsfunktionen (nicht öffentlich)
create or replace function public.ep_pruefen(p_id uuid, p_geheim text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from ep_spieler where id = p_id and geheim = encode(extensions.digest(p_geheim, 'sha256'), 'hex')) then
    raise exception 'Anmeldung ungültig';
  end if;
  update ep_spieler set gesehen = now() where id = p_id and gesehen < now() - interval '5 minutes';
end $$;

create or replace function public.ep_meine_allianz(p_id uuid)
returns uuid language sql stable security definer set search_path = public as $$
  select allianz from ep_mitglied where spieler = p_id
$$;

create or replace function public.ep_neuer_code()
returns text language plpgsql security definer set search_path = public as $$
declare
  z text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';  -- ohne 0/O/1/I
  c text;
begin
  loop
    c := '';
    for i in 1..8 loop
      c := c || substr(z, 1 + floor(random() * length(z))::int, 1);
    end loop;
    exit when not exists (select 1 from ep_allianz where code = c);
  end loop;
  return c;
end $$;

revoke all on function public.ep_pruefen(uuid, text) from public, anon, authenticated;
revoke all on function public.ep_meine_allianz(uuid) from public, anon, authenticated;
revoke all on function public.ep_neuer_code() from public, anon, authenticated;

-- ------------------------------------------------------------------ Spieler
-- Neues Gerät: legt einen Spieler an. Das Geheimnis erzeugt die App und speichert es selbst.
create or replace function public.ep_anmelden(p_geheim text, p_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if length(coalesce(p_geheim, '')) < 24 then raise exception 'Geheimnis zu kurz'; end if;
  insert into ep_spieler (geheim, name) values (encode(extensions.digest(p_geheim, 'sha256'), 'hex'), left(trim(coalesce(p_name, '')), 30))
  returning id into v;
  return v;
end $$;

create or replace function public.ep_name_setzen(p_id uuid, p_geheim text, p_name text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform ep_pruefen(p_id, p_geheim);
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Name zu kurz'; end if;
  update ep_spieler set name = left(trim(p_name), 30) where id = p_id;
end $$;

-- ------------------------------------------------------------------ Allianz
create or replace function public.ep_allianz_gruenden(p_id uuid, p_geheim text, p_name text)
returns text language plpgsql security definer set search_path = public as $$
declare v_code text; v_allianz uuid;
begin
  perform ep_pruefen(p_id, p_geheim);
  if ep_meine_allianz(p_id) is not null then raise exception 'Du bist schon in einer Allianz'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Name zu kurz'; end if;
  v_code := ep_neuer_code();
  insert into ep_allianz (name, code) values (left(trim(p_name), 40), v_code) returning id into v_allianz;
  insert into ep_mitglied (spieler, allianz, rang) values (p_id, v_allianz, 'anfuehrer');
  return v_code;
end $$;

create or replace function public.ep_allianz_beitreten(p_id uuid, p_geheim text, p_code text)
returns text language plpgsql security definer set search_path = public as $$
declare v_allianz uuid; v_name text;
begin
  perform ep_pruefen(p_id, p_geheim);
  select id, name into v_allianz, v_name from ep_allianz where code = upper(replace(trim(p_code), '-', ''));
  if v_allianz is null then raise exception 'Code unbekannt'; end if;
  if (select count(*) from ep_mitglied where allianz = v_allianz) >= 40 then raise exception 'Allianz ist voll'; end if;
  -- schon in einer anderen Allianz? Erst sauber austreten (Anführer-Rolle wird weitergegeben)
  if ep_meine_allianz(p_id) is not null and ep_meine_allianz(p_id) <> v_allianz then
    perform ep_allianz_verlassen(p_id, p_geheim);
  end if;
  insert into ep_mitglied (spieler, allianz) values (p_id, v_allianz)
  on conflict (spieler) do update set allianz = excluded.allianz, rang = 'mitglied', seit = now();
  return v_name;
end $$;

create or replace function public.ep_allianz_verlassen(p_id uuid, p_geheim text)
returns void language plpgsql security definer set search_path = public as $$
declare v_allianz uuid; v_nachfolger uuid;
begin
  perform ep_pruefen(p_id, p_geheim);
  v_allianz := ep_meine_allianz(p_id);
  if v_allianz is null then return; end if;
  delete from ep_mitglied where spieler = p_id;
  if not exists (select 1 from ep_mitglied where allianz = v_allianz) then
    delete from ep_allianz where id = v_allianz;        -- letzte Person -> Allianz weg
  elsif not exists (select 1 from ep_mitglied where allianz = v_allianz and rang = 'anfuehrer') then
    select spieler into v_nachfolger from ep_mitglied where allianz = v_allianz
      order by (rang = 'vize') desc, seit limit 1;
    update ep_mitglied set rang = 'anfuehrer' where spieler = v_nachfolger;
  end if;
end $$;

create or replace function public.ep_allianz_info(p_id uuid, p_geheim text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_allianz uuid;
begin
  perform ep_pruefen(p_id, p_geheim);
  v_allianz := ep_meine_allianz(p_id);
  if v_allianz is null then return null; end if;
  return (
    select jsonb_build_object(
      'name', a.name, 'code', a.code,
      'rang', (select rang from ep_mitglied where spieler = p_id),
      'mitglieder', coalesce((
        select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'rang', m.rang,
                                            'gesehen', s.gesehen) order by (m.rang = 'anfuehrer') desc, (m.rang = 'vize') desc, lower(s.name))
        from ep_mitglied m join ep_spieler s on s.id = m.spieler where m.allianz = a.id), '[]'::jsonb))
    from ep_allianz a where a.id = v_allianz);
end $$;

-- Anführer: Rang vergeben (vize/mitglied/anfuehrer = übergeben) oder rauswerfen (p_rang = 'raus')
create or replace function public.ep_rang_setzen(p_id uuid, p_geheim text, p_ziel uuid, p_rang text)
returns void language plpgsql security definer set search_path = public as $$
declare v_allianz uuid;
begin
  perform ep_pruefen(p_id, p_geheim);
  v_allianz := ep_meine_allianz(p_id);
  if (select rang from ep_mitglied where spieler = p_id) <> 'anfuehrer' then raise exception 'Nur der Anführer darf das'; end if;
  if p_ziel = p_id or ep_meine_allianz(p_ziel) is distinct from v_allianz then raise exception 'Ungültig'; end if;
  if p_rang = 'raus' then
    delete from ep_mitglied where spieler = p_ziel;
  elsif p_rang = 'anfuehrer' then
    update ep_mitglied set rang = 'anfuehrer' where spieler = p_ziel;
    update ep_mitglied set rang = 'vize' where spieler = p_id;
  elsif p_rang in ('vize', 'mitglied') then
    update ep_mitglied set rang = p_rang where spieler = p_ziel;
  else
    raise exception 'Unbekannter Rang';
  end if;
end $$;

-- Anführer: neuen Beitritts-Code erzeugen (alter Code/QR gilt dann nicht mehr)
create or replace function public.ep_code_neu(p_id uuid, p_geheim text)
returns text language plpgsql security definer set search_path = public as $$
declare v text;
begin
  perform ep_pruefen(p_id, p_geheim);
  if (select rang from ep_mitglied where spieler = p_id) <> 'anfuehrer' then raise exception 'Nur der Anführer darf das'; end if;
  v := ep_neuer_code();
  update ep_allianz set code = v where id = ep_meine_allianz(p_id);
  return v;
end $$;

-- ------------------------------------------------------------------ Kriege
-- Anführer und Vize tragen ein (p_krieg_id = null -> neu, sonst ändern)
create or replace function public.ep_krieg_speichern(p_id uuid, p_geheim text, p_krieg_id bigint, p_daten jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_allianz uuid; v bigint;
begin
  perform ep_pruefen(p_id, p_geheim);
  v_allianz := ep_meine_allianz(p_id);
  if (select rang from ep_mitglied where spieler = p_id) not in ('anfuehrer', 'vize') then
    raise exception 'Nur Anführer und Vize dürfen Kriege eintragen';
  end if;
  if length(p_daten::text) > 60000 then raise exception 'Zu viele Daten'; end if;
  if p_krieg_id is null then
    insert into ep_krieg (allianz, daten, von) values (v_allianz, p_daten, p_id) returning id into v;
  else
    update ep_krieg set daten = p_daten, geaendert = now() where id = p_krieg_id and allianz = v_allianz returning id into v;
    if v is null then raise exception 'Krieg nicht gefunden'; end if;
  end if;
  return v;
end $$;

create or replace function public.ep_krieg_loeschen(p_id uuid, p_geheim text, p_krieg_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform ep_pruefen(p_id, p_geheim);
  if (select rang from ep_mitglied where spieler = p_id) not in ('anfuehrer', 'vize') then
    raise exception 'Nur Anführer und Vize dürfen Kriege löschen';
  end if;
  delete from ep_krieg where id = p_krieg_id and allianz = ep_meine_allianz(p_id);
end $$;

create or replace function public.ep_kriege(p_id uuid, p_geheim text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform ep_pruefen(p_id, p_geheim);
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', k.id, 'daten', k.daten, 'erstellt', k.erstellt, 'geaendert', k.geaendert,
                                        'von', (select name from ep_spieler where id = k.von)) order by k.id desc)
    from (select * from ep_krieg where allianz = ep_meine_allianz(p_id) order by id desc limit 60) k), '[]'::jsonb);
end $$;

-- ------------------------------------------------------------------ Chat
create or replace function public.ep_chat_senden(p_id uuid, p_geheim text, p_text text)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_allianz uuid; v bigint;
begin
  perform ep_pruefen(p_id, p_geheim);
  v_allianz := ep_meine_allianz(p_id);
  if v_allianz is null then raise exception 'Keine Allianz'; end if;
  if length(trim(coalesce(p_text, ''))) = 0 then return null; end if;
  -- Bremse gegen Spam: höchstens 20 Nachrichten pro Minute
  if (select count(*) from ep_chat where von = p_id and zeit > now() - interval '1 minute') >= 20 then
    raise exception 'Zu viele Nachrichten – kurz warten';
  end if;
  insert into ep_chat (allianz, von, name, text)
  values (v_allianz, p_id, (select name from ep_spieler where id = p_id), left(trim(p_text), 1000))
  returning id into v;
  -- nur die letzten 2000 Nachrichten je Allianz behalten
  delete from ep_chat where allianz = v_allianz and id < v - 2000;
  return v;
end $$;

-- Neue Nachrichten seit p_nach (0 = die letzten 100)
create or replace function public.ep_chat_lesen(p_id uuid, p_geheim text, p_nach bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform ep_pruefen(p_id, p_geheim);
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'von', c.von, 'name', c.name, 'text', c.text, 'zeit', c.zeit) order by c.id)
    from (select * from ep_chat where allianz = ep_meine_allianz(p_id) and id > coalesce(p_nach, 0)
          order by id desc limit 100) c), '[]'::jsonb);
end $$;

-- ------------------------------------------------------------------ Freigaben
grant execute on function public.ep_anmelden(text, text) to anon, authenticated;
grant execute on function public.ep_name_setzen(uuid, text, text) to anon, authenticated;
grant execute on function public.ep_allianz_gruenden(uuid, text, text) to anon, authenticated;
grant execute on function public.ep_allianz_beitreten(uuid, text, text) to anon, authenticated;
grant execute on function public.ep_allianz_verlassen(uuid, text) to anon, authenticated;
grant execute on function public.ep_allianz_info(uuid, text) to anon, authenticated;
grant execute on function public.ep_rang_setzen(uuid, text, uuid, text) to anon, authenticated;
grant execute on function public.ep_code_neu(uuid, text) to anon, authenticated;
grant execute on function public.ep_krieg_speichern(uuid, text, bigint, jsonb) to anon, authenticated;
grant execute on function public.ep_krieg_loeschen(uuid, text, bigint) to anon, authenticated;
grant execute on function public.ep_kriege(uuid, text) to anon, authenticated;
grant execute on function public.ep_chat_senden(uuid, text, text) to anon, authenticated;
grant execute on function public.ep_chat_lesen(uuid, text, bigint) to anon, authenticated;
