-- Querubín Logistics. Aplicar en una transacción después de base.sql y archivo.sql.
-- El propietario de contexto() debe poder leer la sesión de Auth del titular.
-- En Supabase lo hace postgres. No se modifican tablas ni políticas de Auth.
set local lock_timeout='5s';
set local statement_timeout='30s';
select pg_advisory_xact_lock(46173,1);

-- La identidad de nómina se provisiona por SQL administrativo, fuera del padrón.
-- Requiere además app_metadata.role = 'nomina'. Borrar el vínculo revoca el acceso.
create table if not exists privado.operadores_nomina (
    usuario_id uuid primary key references auth.users(id) on delete cascade,
    creado_en timestamptz not null default now()
);
comment on table privado.operadores_nomina is 'Cuentas técnicas de lectura de nómina, independientes del padrón laboral';
alter table privado.operadores_nomina enable row level security;
alter table privado.operadores_nomina force row level security;
revoke all on privado.operadores_nomina from public, anon, authenticated, service_role;
drop policy if exists operador_sesion on privado.operadores_nomina;
create policy operador_sesion on privado.operadores_nomina for select to current_user
    using (usuario_id = (select auth.uid()));

create or replace function privado.contexto() returns privado.sujeto
language plpgsql stable security definer set search_path='' as $$
declare
    claims jsonb := (select auth.jwt());
    usuario uuid;
    sujeto privado.sujeto;
begin
    if claims->>'role' is distinct from 'authenticated'
       or claims->'is_anonymous' is distinct from 'false'::jsonb
       or pg_input_is_valid(claims->>'sub','uuid') is not true
       or pg_input_is_valid(claims->>'session_id','uuid') is not true then
        return null;
    end if;
    usuario := (select auth.uid());
    if usuario is distinct from (claims->>'sub')::uuid or not exists (
        select from auth.sessions s
        where s.user_id=usuario and s.id=(claims->>'session_id')::uuid
          and (s.not_after is null or s.not_after>statement_timestamp())
    ) then
        return null;
    end if;

    -- Una vinculación doble invalida ambos perfiles. Sin emp_id ni área no hay
    -- acceso a permisos, saldos, constancias, avisos o funciones de resolución.
    if exists (select from privado.operadores_nomina o where o.usuario_id=usuario) then
        if claims->'app_metadata'->>'role'='nomina'
           and not exists (select from privado.identidades i where i.usuario_id=usuario) then
            return row(null,null,'nomina')::privado.sujeto;
        end if;
        return null;
    end if;

    select e.emp_id,e.area,e.rol into sujeto
    from privado.identidades i join public.tbl_empleados e using(emp_id)
    where i.usuario_id=usuario and claims->'app_metadata'->>'role'=e.rol
      and (i.proveedor='email' or exists (
          select from privado.correos_autorizados c
          where c.email=i.correo_google and c.emp_id=e.emp_id and c.rol=e.rol and c.activo
      ));
    return sujeto;
end $$;

-- El directorio sigue disponible por área. Los permisos de columna se aplican
-- también a filtros y ordenaciones, con independencia de la proyección REST.
revoke select(factor,sbc) on public.tbl_empleados from public,anon,authenticated;

-- El rol SQL compartido no puede leer estas columnas directamente. Solo esta
-- proyección privada, sin parámetros, filtra los titulares antes de devolverlas.
create or replace function privado.bases_visibles()
returns table (emp_id text, factor text, sbc text)
language sql stable security definer set search_path='' as $$
    select e.emp_id,e.factor::text,e.sbc::text
    from public.tbl_empleados e cross join privado.contexto() p
    where (select auth.uid()) is not null
      and (p.emp_id=e.emp_id or p.rol in ('rh','nomina'));
$$;
revoke all on function privado.bases_visibles() from public,anon,authenticated,service_role;
grant execute on function privado.bases_visibles() to authenticated;
create or replace view public.bases_nomina with (security_invoker=true,security_barrier=true) as
    select emp_id,factor,sbc from privado.bases_visibles();
comment on view public.bases_nomina is 'SBC y factor exactos del titular. Lectura global de RH y nómina.';
revoke all on public.bases_nomina from public,anon,authenticated,service_role;
grant select on public.bases_nomina to authenticated;

alter policy titular_o_rh on public.tbl_nomina_quincenal
    using (emp_id=(select (privado.contexto()).emp_id)
           or (select (privado.contexto()).rol) in ('rh','nomina'));

-- La FK (emp_id,area) ya garantiza el área del recibo. Evitar abrir el directorio
-- completo a nómina también evita que sus saldos o certificados sean visibles.
create or replace view public.recibos with (security_invoker=true,security_barrier=true) as
select n.emp_id,n.periodo_id,n.area,n.sueldo::text,n.aguinaldo::text,
       n.prima::text,n.vales::text,n.gravado::text,n.mensual::text,n.isr_bruto::text,
       n.subsidio::text,n.isr::text,n.sbc::text,n.cotizados,n.imss::text,n.neto::text
from public.tbl_nomina_quincenal n;
comment on view public.recibos is 'Recibos propios o globales para RH y nómina, importes exactos en MXN como texto';

create or replace view public.mi_perfil with (security_invoker=true) as
select emp_id,alias,area,rol from public.tbl_empleados
where emp_id=(select (privado.contexto()).emp_id)
union all
select null::text,'Nómina'::text,null::text,'nomina'::text
where (select (privado.contexto()).rol)='nomina';

-- Conciliación interna. Ninguna ampliación para vacaciones o Storage.
alter policy lectura on privado.rh_pagos
    using (clave=(select (privado.contexto()).emp_id)
           or (select (privado.contexto()).rol) in ('rh','nomina'));
alter policy lectura on privado.rh_salarios
    using ((select (privado.contexto()).rol) in ('rh','nomina'));
alter policy lectura on privado.rh_creditos
    using ((select (privado.contexto()).rol) in ('rh','nomina'));
alter policy lectura on privado.rh_patronal
    using ((select (privado.contexto()).rol) in ('rh','nomina'));

notify pgrst, 'reload schema';
comment on column privado.operadores_nomina.usuario_id is 'Identidad administrativa de Supabase Auth sin plaza laboral';
comment on column privado.operadores_nomina.creado_en is 'Fecha y hora de la autorización de lectura';
