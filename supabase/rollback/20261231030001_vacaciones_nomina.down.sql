-- Solo para el PostgreSQL aislado de qa-sql/verificar.sh: deja la base como antes de la migración base.
-- No es una reversión de producción (borraría datos). En producción se restaura un respaldo verificado.
do $$
begin
    if current_setting('listen_addresses') <> '' or to_regrole('migrador') is null then
        raise exception 'La reversión total solo corre en el PostgreSQL aislado de QA';
    end if;
end $$;

drop trigger if exists ql_google_admitir on auth.users;
drop trigger if exists ql_google_vincular on auth.users;
drop trigger if exists ql_google_identidad on auth.identities;
drop policy if exists querubin_avisos on realtime.messages;
drop policy if exists querubin_solo_vacaciones_nomina on storage.objects;
drop policy if exists querubin_descarga_rh on storage.objects;
delete from storage.buckets where id = 'mision-querubin-logistics';

alter default privileges in schema privado revoke all on tables from service_role;
alter default privileges in schema staging revoke all on tables from service_role;
drop schema privado cascade;
drop schema staging cascade;

-- Lo que queda en public es de la migración base: vistas, tablas y funciones del producto.
do $$
declare
    orden text;
begin
    for orden in
        select format('drop view if exists %I.%I cascade', n.nspname, c.relname)
        from pg_class c join pg_namespace n on n.oid = c.relnamespace
        where n.nspname = 'public' and c.relkind in ('v', 'm')
    loop
        execute orden;
    end loop;
    for orden in
        select format('drop table if exists %I.%I cascade', n.nspname, c.relname)
        from pg_class c join pg_namespace n on n.oid = c.relnamespace
        where n.nspname = 'public' and c.relkind in ('r', 'p')
    loop
        execute orden;
    end loop;
    for orden in
        select format('drop function if exists %s cascade', p.oid::regprocedure)
        from pg_proc p where p.pronamespace = 'public'::regnamespace
    loop
        execute orden;
    end loop;
end $$;
