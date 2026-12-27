-- Inventario de RH. Las extensiones de PostgreSQL conservan sus propios metadatos.
begin;
set local plpgsql.check_asserts = on;

do $$
declare
    faltantes text;
begin
    with relaciones as (
        select c.oid, c.oid::regclass::text as nombre
        from pg_class c join pg_namespace n on n.oid=c.relnamespace
        where n.nspname in ('public','privado','staging') and c.relkind in ('r','p','v','m')
          and not exists (select from pg_depend d where d.classid='pg_class'::regclass
                          and d.objid=c.oid and d.deptype='e')
    ), catalogo(nombre, descripcion) as (
        select nombre, obj_description(oid,'pg_class') from relaciones
        union all
        select r.nombre||'.'||a.attname, col_description(r.oid,a.attnum)
        from relaciones r join pg_attribute a on a.attrelid=r.oid
        where a.attnum>0 and not a.attisdropped
        union all
        select f.oid::regprocedure::text, obj_description(f.oid,'pg_proc')
        from pg_proc f join pg_namespace n on n.oid=f.pronamespace
        where n.nspname in ('public','privado','staging') and f.prokind in ('f','p')
          and not exists (select from pg_depend d where d.classid='pg_proc'::regclass
                          and d.objid=f.oid and d.deptype='e')
    )
    select string_agg(nombre, ', ' order by nombre) into faltantes
    from catalogo where descripcion is null or descripcion !~ '[^[:space:]]';

    assert faltantes is null, 'Faltan descripciones en el catálogo de RH — '||faltantes;
end $$;

rollback;
