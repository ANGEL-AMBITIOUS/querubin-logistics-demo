-- Solo lectura en Studio. Documentos cuenta las filas visibles en el proyecto.
-- Cada ejemplo cambia un dato crítico. Las cifras de ensayo no acreditan movimientos.
with ejemplos(caso, neto, dias, acuse, retenido, enterado) as (
  values ('Válido', 1375.00, 1, date '2026-12-18', 150.00, 225.00),
         ('Error',  1374.99, 2, date '2026-12-17', 149.99, 224.99)
), pruebas as (
  select e.caso, p.*
  from ejemplos e cross join lateral (values
    ('Pagos_RH', (select count(*) from privado.rh_pagos),
     'Neto MXN = 1,500 − 120 − 5 − 0 − 0', e.neto::text,
     1500 = 120 + 5 + 0 + 0 + e.neto, 'Válido'),
    ('Vacaciones_RH', (select count(*) from privado.rh_vacaciones),
     'Días disfrutados del 18 al 18 dic 2026', e.dias::text,
     e.dias between 1 and date '2026-12-18' - date '2026-12-18' + 1, 'Válido'),
    ('Salarios_IDSE', (select count(*) from privado.rh_salarios),
     'Acuse desde el 18 dic 2026', to_char(e.acuse,'YYYY-MM-DD'),
     e.acuse >= date '2026-12-18', 'Operado'),
    ('Creditos_RH', (select count(*) from privado.rh_creditos),
     'Retención MXN igual a cuota de 150.00', e.retenido::text,
     150.00 - e.retenido = 0 and e.retenido = 150.00, 'Cuadra'),
    ('Patronal_RH', (select count(*) from privado.rh_patronal),
     'Enterado MXN = redondear(9,000 × 2.5 %, 2)', e.enterado::text,
     round(9000 * 0.025, 2) = 225.00 and e.enterado = 225.00, 'Cuadra')
  ) as p(hoja, documentos, regla, dato_sintetico, cumple, control)
)
select hoja, documentos, caso as ensayo, regla, dato_sintetico,
       case when cumple then control else 'Rechazar' end as resultado,
       (caso='Válido') = cumple as coincide
from pruebas order by hoja, caso desc;
