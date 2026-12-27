-- Solo para revertir un ensayo aislado, en transacción. Retira los vínculos
-- técnicos y restaura el acceso anterior a factor y SBC en el directorio de área.
set local lock_timeout='5s';
set local statement_timeout='30s';
select pg_advisory_xact_lock(46173,1);

-- Revertir solo en una instalación vacía. La validación ve las filas ocultas por RLS.
lock table privado.operadores_nomina, public.meta_carga in access exclusive mode;
alter table privado.operadores_nomina add constraint exigir_operador_vacio check(false);
alter table public.meta_carga add constraint exigir_lote_vacio check(false);
alter table public.meta_carga drop constraint exigir_lote_vacio;
alter policy lectura on privado.rh_pagos
    using ((select (privado.contexto()).rol)='rh' or clave=(select (privado.contexto()).emp_id));
alter policy lectura on privado.rh_salarios using ((select (privado.contexto()).rol)='rh');
alter policy lectura on privado.rh_creditos using ((select (privado.contexto()).rol)='rh');
alter policy lectura on privado.rh_patronal using ((select (privado.contexto()).rol)='rh');
alter policy titular_o_rh on public.tbl_nomina_quincenal
    using (emp_id=(select (privado.contexto()).emp_id) or (select (privado.contexto()).rol)='rh');

create or replace view public.mi_perfil with (security_invoker=true) as
select emp_id,alias,area,rol from public.tbl_empleados
where emp_id=(select (privado.contexto()).emp_id);
create or replace view public.recibos with (security_invoker=true) as
select n.emp_id,n.periodo_id,e.area,n.sueldo::text,n.aguinaldo::text,
       n.prima::text,n.vales::text,n.gravado::text,n.mensual::text,n.isr_bruto::text,
       n.subsidio::text,n.isr::text,n.sbc::text,n.cotizados,n.imss::text,n.neto::text
from public.tbl_nomina_quincenal n join public.tbl_empleados e using (emp_id);
comment on view public.recibos is 'Nómina propia o de RH, importes exactos en MXN como texto';

drop view if exists public.bases_nomina;
drop function if exists privado.bases_visibles();
grant select(factor,sbc) on public.tbl_empleados to authenticated;

create or replace function privado.contexto() returns privado.sujeto
language plpgsql stable security definer set search_path='' as $$
declare claims jsonb:=(select auth.jwt()); sujeto privado.sujeto;
begin
 if claims->>'role' is distinct from 'authenticated' or claims->'is_anonymous' is distinct from 'false'::jsonb
    or pg_input_is_valid(claims->>'sub','uuid') is not true or pg_input_is_valid(claims->>'session_id','uuid') is not true then return null; end if;
 select e.emp_id,e.area,e.rol into sujeto from privado.identidades i join public.tbl_empleados e using(emp_id)
 join auth.sessions s on s.user_id=i.usuario_id and s.id=(claims->>'session_id')::uuid
 where i.usuario_id=(select auth.uid()) and claims->'app_metadata'->>'role'=e.rol
   and (s.not_after is null or s.not_after>statement_timestamp())
   and (i.proveedor='email' or exists(select from privado.correos_autorizados c where c.email=i.correo_google and c.emp_id=e.emp_id and c.rol=e.rol and c.activo));
 return sujeto;
end $$;
drop table if exists privado.operadores_nomina;
notify pgrst, 'reload schema';
