-- Reversión transaccional para PG17 desechable. No elimina objetos de Storage.
set local lock_timeout = '5s';
set local statement_timeout = '30s';
do $$
begin
    if to_regclass('storage.objects') is not null
       and exists (
           select from pg_attribute where attrelid=to_regclass('storage.buckets')
             and attname='file_size_limit' and not attisdropped
       ) then
        if exists (select from storage.objects where bucket_id='mision-querubin-logistics') then
            raise exception 'El bucket debe estar vacío antes de revertir';
        end if;
        drop policy if exists querubin_descarga_rh on storage.objects;
        delete from storage.buckets where id='mision-querubin-logistics';
    end if;
    if to_regclass('realtime.messages') is not null then
        drop policy if exists querubin_avisos on realtime.messages;
    end if;
end;
$$;

drop view if exists public.cola_rh;
drop view if exists public.cobertura;
drop view if exists public.resumen_rh;
drop view if exists public.certificados;
drop view if exists public.solicitudes;
drop view if exists public.saldos;
drop view if exists public.recibos;
drop view if exists public.mi_perfil;

drop function if exists public.mis_canales();
drop function if exists public.resolver_solicitud_vacaciones(text,boolean,text);
drop function if exists public.solicitar_vacaciones(date,date);
-- Las tablas, disparadores y funciones internas pertenecen a estos dos esquemas.
-- No se elimina la extensión compartida de PostgreSQL.
drop schema if exists privado cascade;
drop schema if exists staging cascade;
notify pgrst, 'reload schema';
