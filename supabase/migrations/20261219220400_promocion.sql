-- Guardar la procedencia anterior. No altera las cuentas ni los folios en curso.
set local lock_timeout='5s';
set local statement_timeout='30s';
create table privado.historial_lotes(
 lote text primary key check (lote ~ '^[0-9a-f]{64}$'),
 sustituido_por text not null check (sustituido_por ~ '^[0-9a-f]{64}$' and sustituido_por<>lote),
 sustituido_en timestamptz not null default statement_timestamp(),
 comprobante jsonb not null,
 proyeccion jsonb not null
);
comment on table privado.historial_lotes is 'Carga previa y comprobante originales. Acceso administrativo exclusivamente.';
comment on column privado.historial_lotes.lote is 'SHA-256 del libro sustituido';
comment on column privado.historial_lotes.sustituido_por is 'Huella de la nueva carga';
comment on column privado.historial_lotes.sustituido_en is 'Hora de promoción';
comment on column privado.historial_lotes.comprobante is 'Control anterior';
comment on column privado.historial_lotes.proyeccion is 'Datos anteriores en orden de origen';
alter table privado.historial_lotes enable row level security;
alter table privado.historial_lotes force row level security;
revoke all on privado.historial_lotes from public,anon,authenticated,service_role;
create policy solo_admin on privado.historial_lotes as restrictive for all to anon,authenticated using(false) with check(false);

create function privado.promover_maestro(anterior text, previo jsonb, siguiente text, datos jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 original jsonb;
 z record;
 n integer;
begin
 perform pg_advisory_xact_lock(46173,1);
 if anterior is distinct from 'f722945d3e9e3b274372b3594a815d1bccd814d3cd073fa95596d1637ca24d45'
 or siguiente is distinct from 'fcc6088415e6eb5668e90eba8d30251a09181586561f25d4316bc5aeec29e129'
 or encode(sha256(convert_to(datos::text,'UTF8')),'hex') is distinct from 'f705d323a0bc1cf0451bb1d86896f58b3a5ab10e968aac03919f0dceb5edc6ea'
 then raise exception 'Lote no certificado'; end if;
 lock table public.meta_carga, staging.registros, public.tbl_empleados, public.tbl_nomina_quincenal,
 public.tbl_solicitudes_vac, public.tbl_certificados, public.tbl_auditoria, privado.identidades,
 privado.rh_pagos,privado.rh_salarios,privado.rh_vacaciones,privado.rh_patronal,privado.rh_creditos
 in share row exclusive mode;
 if (select count(*) from public.meta_carga)<>1 or (select count(*) from staging.registros)<>56
 then raise exception 'Origen no unitario'; end if;
 select jsonb_object_agg(f,filas) into original from (
  select _origen f,jsonb_agg(dato order by _fila) filas from staging.registros
  where _lote=(select lote from public.meta_carga) group by _origen
 ) a;
 if exists(select from public.meta_carga where lote=siguiente) and original=datos then
   return jsonb_build_object('estado','repetido','lote',siguiente);
 end if;
 if original is null or original is distinct from previo or not exists(select from public.meta_carga where lote=anterior)
 or exists(select from public.tbl_auditoria a where a.actor is not null or a.anterior is not null)
 or (select count(*) from public.tbl_auditoria)<>13
 or (select count(*) from public.tbl_solicitudes_vac)<>13
 or (select count(*) from public.tbl_certificados)<>13
 or (select count(*) from public.tbl_empleados)<>10
 or (select count(*) from public.tbl_nomina_quincenal)<>20
 or exists(select from privado.rh_pagos) or exists(select from privado.rh_salarios)
 or exists(select from privado.rh_vacaciones) or exists(select from privado.rh_creditos)
 or exists(select from privado.rh_patronal) then raise exception 'El corte cambió o ya hubo operación. Conciliar primero'; end if;
 if exists(select from jsonb_populate_recordset(null::public.tbl_empleados,previo->'empleados') x
           full join public.tbl_empleados e using(emp_id) where x.* is distinct from e.*)
 or exists(select from jsonb_populate_recordset(null::public.tbl_nomina_quincenal,previo->'nomina') x
           full join public.tbl_nomina_quincenal e using(emp_id,periodo_id) where x.* is distinct from e.*)
 or exists(select from jsonb_populate_recordset(null::public.tbl_certificados,datos->'certificados') x
           full join public.tbl_certificados e using(folio) where x.* is distinct from e.*)
 or exists(select from jsonb_populate_recordset(null::public.tbl_solicitudes_vac,datos->'solicitudes') x
           full join public.tbl_solicitudes_vac e using(sol_id)
           where (x.sol_id,x.emp_id,x.area,x.inicio,x.fin,x.dias,x.estado) is distinct from
                 (e.sol_id,e.emp_id,e.area,e.inicio,e.fin,e.dias,e.estado) or e.motivo is not null)
 then raise exception 'Divergencia con la versión almacenada'; end if;
 insert into privado.historial_lotes(lote,sustituido_por,comprobante,proyeccion)
 select m.lote,siguiente,to_jsonb(m),original from public.meta_carga m where m.lote=anterior;
 update public.tbl_empleados e set ingreso=x.ingreso, anios=x.anios,derecho=x.derecho,
 laborados=x.laborados,factor=x.factor,sbc=x.sbc
 from jsonb_populate_recordset(null::public.tbl_empleados,datos->'empleados') x
 where (e.emp_id,e.alias,e.rfc,e.sd,e.area,e.rol)=(x.emp_id,x.alias,x.rfc,x.sd,x.area,x.rol);
 get diagnostics n=row_count;
 if n<>10 then raise exception 'Cambio de persona, contrato o ámbito'; end if;
 update public.tbl_nomina_quincenal p set (sueldo,aguinaldo,prima,vales,gravado,mensual,tramo,isr_bruto,subsidio,isr,sbc,cotizados,imss,neto)=
 (x.sueldo,x.aguinaldo,x.prima,x.vales,x.gravado,x.mensual,x.tramo,x.isr_bruto,x.subsidio,x.isr,x.sbc,x.cotizados,x.imss,x.neto)
 from privado.calcular_nomina() x where (p.emp_id,p.periodo_id)=(x.emp_id,x.periodo_id);
 get diagnostics n=row_count;
 if n<>20 or exists(select from jsonb_populate_recordset(null::public.tbl_nomina_quincenal,datos->'nomina') x
           full join public.tbl_nomina_quincenal e using(emp_id,periodo_id) where x.* is distinct from e.*)
 then raise exception 'Diferencia por concepto'; end if;
 if exists(select from jsonb_array_elements(datos->'solicitudes') r
   join public.tbl_solicitudes_vac v on v.sol_id=r->>'sol_id'
   where v.estado='Pendiente' and privado.validacion(v.emp_id,v.inicio,v.fin,v.sol_id) is distinct from r->>'validacion')
 then raise exception 'Validación de solicitud diferente'; end if;
 update staging.registros r set _lote=siguiente,dato=x.item
 from (select fuente,orden+1 fila,item from jsonb_each(datos) f(fuente,serie)
   cross join lateral jsonb_array_elements(serie) with ordinality a(item,orden)) x
 where r._lote=anterior and r._origen=x.fuente and r._fila=x.fila;
 get diagnostics n=row_count;
 if n<>56 then raise exception 'Trazabilidad incompleta'; end if;
 update public.meta_carga set lote=siguiente,workbook_sha256=siguiente,fecha=statement_timestamp(),
 verificaciones=(select jsonb_build_object('recibos_conciliados',count(*),
   'neto_q23',sum(nom.neto) filter(where nom.periodo_id=privado.periodo('Qordinaria')),
   'neto_q24',sum(nom.neto) filter(where nom.periodo_id=privado.periodo('Qextra')),
   'deposito',sum(nom.neto),'vales',sum(nom.vales),'diff',sum(abs(nom.neto-(r.dato->>'neto')::numeric)),
   'tipo','simulacion','q24','proyeccion','anterior',anterior)
   from public.tbl_nomina_quincenal nom join staging.registros r
   on r._origen='nomina' and nom.emp_id=r.dato->>'emp_id' and nom.periodo_id=r.dato->>'periodo_id')
 where lote=anterior;
 select * into strict z from privado.control();
 if z.estado_global is distinct from 'GATE OK' or z.recibos_recalculados<>20 or z.diff::numeric<>0
 then raise exception 'Auditoría final incompatible'; end if;
 return jsonb_build_object('estado','actualizado','lote',siguiente);
end $$;
revoke all on function privado.promover_maestro(text,jsonb,text,jsonb) from public,anon,authenticated,service_role;
comment on function privado.promover_maestro(text,jsonb,text,jsonb) is 'Migración administrativa única del lote verificado. Reintentar no duplica operaciones.';
