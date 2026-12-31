select current_setting('transaction_read_only') as mode,
(select min(workbook_sha256) from public.meta_carga) as origin,
(select jsonb_agg(jsonb_build_object('id',s.sol_id,'key',s.emp_id,'start',s.inicio,'end',s.fin,'status',s.estado,'days',s.dias,'area',s.area,'reason',s.motivo,'diagnosis',s.validacion_cierre,'updated',s.actualizado) order by s.sol_id) from public.tbl_solicitudes_vac s) as requests,
(select jsonb_agg(jsonb_build_object('key',p.emp_id,'area',p.area,'earned',p.derecho,'balance',p.saldo,'approved',p.aprobados) order by p.emp_id) from public.saldos p) as people,
(select jsonb_agg(fecha order by fecha) from public.dias_festivos) as holidays,
(select count(*) from public.tbl_auditoria) as events,
(select coalesce(jsonb_agg(jsonb_build_object('id',v.folio,'key',v.clave,'days',v.dias) order by v.folio),'[]'::jsonb)
 from privado.rh_vacaciones v where v.ciclo<=privado.fecha('Corte') and privado.fecha('Corte')<(v.ciclo+interval '1 year')::date) as closings,
(select count(*) from public.tbl_solicitudes_vac s where not exists(select 1 from public.tbl_auditoria a where a.sol_id=s.sol_id and a.nuevo->>'estado'=s.estado and a.nuevo->>'emp_id'=s.emp_id and (a.nuevo->>'dias')::int=s.dias)) as missing_audit,
(select estado_global from public.v_auditoria_control) as gate;
