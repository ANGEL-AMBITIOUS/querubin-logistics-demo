## Decisión y límite

¿Qué operación cambia, para qué rol y qué debe permanecer inalterado? Indicar la revisión de origen y el plan de reversión. No incluir datos individuales, respuestas de Auth ni secretos.

## Evidencia del commit revisado

Marcar solo con el resultado y el enlace o comando correspondiente. Si un control no aplica, explicar por qué; si no se ejecutó, dejarlo pendiente.

- [ ] SHA del PR y de la base identificados. Diff revisado por otra persona.
- [ ] Migrar, verificar catálogo y permisos, revertir y reaplicar en una base desechable.
- [ ] Verificar acceso propio, ajeno, otra área, anónimo y revocación con identidades aisladas.
- [ ] Probar decisión concurrente, respuesta perdida, recarga de lote y saldo por folio.
- [ ] Contrastar huella del manifiesto y totales sin incorporar libros ni filas al repositorio.
- [ ] Probar interfaz, pérdida de conexión, teclado y regreso. Separar transporte simulado de API real.
- [ ] Enlazar CI remoto y entorno de Preview independiente. Un resultado local no sustituye Actions.

La salud de producción se comprueba después del despliegue autorizado. No ejecutar una migración en producción para aprobar una PR.
