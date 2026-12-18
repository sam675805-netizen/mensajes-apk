# mensajes-apk

Aqui viven los APK de la app Mensajes. Es el repositorio que consulta el actualizador que va dentro de la app: la app pregunta por el ultimo release de este repositorio y baja el primer asset que termine en `.apk`. El codigo de la app esta en el repositorio privado `mensajes`.

## Regla que no se rompe

**Aqui no entra un APK de laboratorio.** Los builds de prueba, los que llevan el chat sembrado o datos falsos, y cualquier cosa que no se le entregaria a una persona, se quedan fuera. Este release es lo que la app va a bajar sola a un telefono de verdad. Si el nombre del archivo trae "pruebas", no entra.

## Como se publica una version

1. El APK se sube en partes de menos de 25 MB a una carpeta temporal del repositorio.
2. Un workflow temporal las une, comprueba el sha256 con `sha256sum -c` y publica el release con dos assets: `Mensajes.apk` y `manifiesto-mensajes.json`.
3. En el mismo commit se borran las partes y el workflow.
4. El manifiesto queda tambien en `main`, con `ver`, `nota`, `apk` (enlace directo al asset), `sha256` y `bytes` del archivo publicado.

La etiqueta lleva el sufijo `-apk` (`v10130-apk`), como las anteriores.

## Como se comprueba

- El release muestra el sha256 de cada asset: se compara con el del APK original.
- El manifiesto se puede pedir en `releases/latest/download/manifiesto-mensajes.json`: su `sha256` tiene que ser el del APK publicado y su `ver`, la version que se acaba de subir.
- Sin sesion ni token, la API de un repositorio privado responde 404. Eso no quiere decir que la app falle: la app manda su token.
