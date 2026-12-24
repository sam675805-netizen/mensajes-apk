# mensajes-apk

Aqui viven los APK de la app Mensajes y, desde el 24 de diciembre de 2026, tambien el de la app de negocio (`MensajesNegocio-<version>.apk`). Es el repositorio que consulta el actualizador que va dentro de la app: la app pregunta por el ultimo release de este repositorio y baja el primer asset que termine en `.apk`. El codigo de la app esta en el repositorio privado `mensajes`.

## Regla que no se rompe

**Aqui no entra un APK de laboratorio.** Los builds de prueba, los que llevan el chat sembrado o datos falsos, y cualquier cosa que no se le entregaria a una persona, se quedan fuera. Este release es lo que la app va a bajar sola a un telefono de verdad. Si el nombre del archivo trae "pruebas", no entra.

## Como se publica la app de negocio

Release con la etiqueta `v<version_code>-negocio`, el APK como asset `MensajesNegocio-<version>.apk`, las notas en el release, y el manifiesto en `releases/v<etiqueta>.json` junto al APK. La pagina de descargas de la organizacion publica lo mismo en su `versiones.json`. Ejemplo: `v10302-negocio` con `MensajesNegocio-302.apk`.

## Como se publica la app personal (archivada)

Este camino es solo de la app personal `Mensajes`, que esta archivada y ya no se ofrece en la pagina de descargas. Se queda escrito para que nadie lo confunda con el de negocio.

1. El APK se sube en partes de menos de 25 MB a una carpeta temporal del repositorio.
2. Un workflow temporal las une, comprueba el sha256 con `sha256sum -c` y publica el release con dos assets: `Mensajes.apk` y `manifiesto-mensajes.json`.
3. En el mismo commit se borran las partes y el workflow.
4. Ese `manifiesto-mensajes.json` ya no esta en `main`: se quito el 24 de diciembre de 2026 porque apuntaba a la 10186, archivada, y ningun codigo lo lee. Si algun dia se vuelve a correr `publicar-apk.yml` para la app personal, lo reescribe.

La etiqueta de este camino lleva el sufijo `-apk` (`v10130-apk`), como las anteriores.

## Como se comprueba

- El release muestra el sha256 de cada asset: se compara con el del APK original.
- El manifiesto de la app de negocio esta en `releases/v<etiqueta>.json` y en el `versiones.json` de la pagina de descargas: su `sha256` y sus `bytes` tienen que ser los del APK que se esta sirviendo.
- El manifiesto viejo de la app personal (`manifiesto-mensajes.json`) ya no existe en `main`. La app de negocio no lo lee: su actualizacion va por la API del ultimo release.
- Sin sesion ni token, la API de un repositorio privado responde 404. Eso no quiere decir que la app falle: la app manda su token.
