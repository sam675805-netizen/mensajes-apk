#!/usr/bin/env node
// Manda el aviso de version nueva a todos los telefonos por FCM v1.
//
// Uso: node tools/aviso-push.mjs <version> <nota> [sha256]
//   FCM_SERVICE_ACCOUNT  el JSON de la cuenta de servicio, entero, en una variable.
//                        En GitHub Actions viene de un secreto, nunca del arbol.
//
// Que hace: firma un JWT con la llave de la cuenta de servicio, lo cambia por un token
// de acceso, y manda UN mensaje al tema `versiones`. Todos los aparatos suscritos a ese
// tema lo reciben; nadie necesita saber el token de cada telefono.
//
// Sin dependencias: solo Node (crypto + fetch). Nada de npm install en el flujo.
import crypto from 'node:crypto';

const [version, nota, sha] = process.argv.slice(2);
if (!version) {
  console.error('FALLA: falta la version. Uso: node tools/aviso-push.mjs <version> <nota> [sha256]');
  process.exit(2);
}

// Dos formas de entrar, y ninguna obliga a guardar una llave privada:
//   A) FCM_ACCESS_TOKEN: un token de acceso ya emitido. Es lo que deja la identidad
//      federada (el paso de autenticacion lo pide y lo pasa aqui). No hay llave.
//   B) FCM_SERVICE_ACCOUNT: el JSON de la cuenta de servicio, para cuando no hay
//      identidad federada. Es el camino viejo y obliga a guardar un secreto.
const tokenDirecto = (process.env.FCM_ACCESS_TOKEN || '').trim();
const crudo = process.env.FCM_SERVICE_ACCOUNT;

if (!tokenDirecto && !crudo) {
  console.error('FALLA: no hay FCM_ACCESS_TOKEN ni FCM_SERVICE_ACCOUNT en el entorno.');
  process.exit(2);
}

let sa = null;
if (!tokenDirecto) {
  try { sa = JSON.parse(crudo); } catch (e) {
    console.error('FALLA: FCM_SERVICE_ACCOUNT no es JSON valido: ' + e.message);
    process.exit(2);
  }
  for (const campo of ['client_email', 'private_key', 'project_id']) {
    if (!sa[campo]) { console.error('FALLA: a la cuenta de servicio le falta ' + campo); process.exit(2); }
  }
}
const proyecto = (process.env.FCM_PROJECT_ID || (sa && sa.project_id) || 'mensajes-e17cf').trim();

const b64 = (o) => Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url');

let token;
if (tokenDirecto) {
  token = tokenDirecto;
} else {
// 1. JWT firmado con la llave privada de la cuenta de servicio.
const ahora = Math.floor(Date.now() / 1000);
const cabeza = b64({ alg: 'RS256', typ: 'JWT' });
const cuerpo = b64({
  iss: sa.client_email,
  scope: 'https://www.googleapis.com/auth/firebase.messaging',
  aud: 'https://oauth2.googleapis.com/token',
  iat: ahora,
  exp: ahora + 3600,
});
const firma = crypto.createSign('RSA-SHA256').update(cabeza + '.' + cuerpo).sign(sa.private_key, 'base64url');
const jwt = cabeza + '.' + cuerpo + '.' + firma;

// 2. El token de acceso.
const rToken = await fetch('https://oauth2.googleapis.com/token', {
  method: 'POST',
  headers: { 'content-type': 'application/x-www-form-urlencoded' },
  body: new URLSearchParams({
    grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
    assertion: jwt,
  }),
});
const tToken = await rToken.text();
if (!rToken.ok) { console.error('FALLA: no pude pedir el token: ' + rToken.status + ' ' + tToken); process.exit(1); }
token = JSON.parse(tToken).access_token;
}

// 3. El aviso. Los campos van en `data` para que la app los lea tal cual: la app
//    dibuja la notificacion ella misma (Push.java), no la del sistema.
const mensaje = {
  message: {
    topic: 'versiones',
    data: {
      tipo: 'version',
      titulo: 'Version nueva',
      texto: nota || ('Ya esta la ' + version + ' de Mensajes'),
      version: String(version),
      sha256: sha || '',
    },
    android: { priority: 'high' },
  },
};

const rEnv = await fetch('https://fcm.googleapis.com/v1/projects/' + proyecto + '/messages:send', {
  method: 'POST',
  headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json' },
  body: JSON.stringify(mensaje),
});
const tEnv = await rEnv.text();
if (!rEnv.ok) { console.error('FALLA: FCM rechazo el aviso: ' + rEnv.status + ' ' + tEnv); process.exit(1); }
console.log('aviso enviado al tema versiones: ' + tEnv);
