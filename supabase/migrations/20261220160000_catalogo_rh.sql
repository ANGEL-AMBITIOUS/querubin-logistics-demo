set local lock_timeout='5s';
set local statement_timeout='30s';

-- Las vistas no heredan los comentarios de sus columnas de origen.
-- Conservar descripciones existentes. Los comentarios son visibles en el catálogo.
do $$
declare
    campo text;
    descripcion text;
begin
    for campo, descripcion in values
        ('emp_id', 'Clave interna de la persona simulada. Enlaza con public.tbl_empleados.emp_id del padrón.'),
        ('factor', 'Factor de integración del salario, sin unidad. Texto con diez decimales para conservar la precisión.'),
        ('sbc', 'Salario base de cotización diario de la simulación, en MXN. Texto con dos decimales.')
    loop
        if col_description('public.bases_nomina'::regclass, (
            select attnum from pg_attribute where attrelid='public.bases_nomina'::regclass
            and attname=campo and not attisdropped
        )) is null then
            execute format('comment on column public.bases_nomina.%I is %L', campo, descripcion);
        end if;
    end loop;

    if obj_description('privado.bases_visibles()'::regprocedure, 'pg_proc') is null then
        comment on function privado.bases_visibles() is
            'Devuelve el factor y el SBC del titular autenticado. RH y nómina consultan el padrón completo de la simulación.';
    end if;
end $$;
