-- Dobles locales de los objetos del servicio que consumen las migraciones.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create role migrador nologin nosuperuser nobypassrls;
grant create on database postgres to migrador;
grant create on schema public to migrador;
alter default privileges for role migrador in schema public grant all on tables to anon, authenticated;
alter default privileges for role migrador in schema public grant execute on functions to anon, authenticated;
create schema auth;
create schema storage authorization migrador;
create schema realtime authorization migrador;
create schema extensions authorization migrador;
grant usage on schema auth to migrador, authenticated, service_role;
grant usage on schema storage, realtime to anon, authenticated, service_role;

create table auth.users(id uuid primary key, email text, raw_app_meta_data jsonb);
create table auth.identities(user_id uuid references auth.users, provider text, identity_data jsonb);
create table auth.sessions(id uuid primary key, user_id uuid references auth.users, not_after timestamptz);
-- El propietario puede instalar y retirar los disparadores de admisión.
alter table auth.users owner to migrador;
alter table auth.identities owner to migrador;
grant select on auth.sessions to migrador;
create function auth.jwt() returns jsonb language sql stable as $$
    select nullif(current_setting('request.jwt.claims', true), '')::jsonb
$$;
create function auth.uid() returns uuid language sql stable as $$
    select (auth.jwt()->>'sub')::uuid
$$;

set role migrador;
-- La reversión conserva esta extensión compartida.
create extension btree_gist with schema extensions;
create table storage.buckets(
    id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]
);
create table storage.objects(bucket_id text);
create table realtime.messages(extension text, topic text);
create table realtime.avisos(datos jsonb, evento text, canal text, privado boolean);
create function realtime.topic() returns text language sql stable as $$
    select current_setting('realtime.topic', true)
$$;
create function realtime.send(jsonb, text, text, boolean) returns void language sql as $$
    insert into realtime.avisos values ($1, $2, $3, $4)
$$;
alter table storage.objects enable row level security;
alter table realtime.messages enable row level security;
grant select, insert, update, delete on storage.objects, realtime.messages to anon, authenticated;
