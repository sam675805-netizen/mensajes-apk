set -u
DEBIAN_FRONTEND=noninteractive
APT_LISTCHANGES_FRONTEND=none
DEBCONF_NONINTERACTIVE_SEEN=true
export DEBIAN_FRONTEND APT_LISTCHANGES_FRONTEND DEBCONF_NONINTERACTIVE_SEEN
if [ ! -t 0 ]; then
  printf 'AVISO: el script viene por un tubo (curl ... | bash). Todo lo que pueda preguntar leera de /dev/null, no del script.\n'
fi
T="$HOME/taller-apk"
SDK="$T/sdk"
JAR="$SDK/android.jar"
KS="$T/prueba.jks"
PWF="$T/prueba.pass"
ZIPURL="https://dl.google.com/android/repository/platform-35_r02.zip"
pasa(){ printf 'PASA  %s\n' "$1"; }
falla(){ printf 'FALLA %s\n      motivo: %s\n' "$1" "${2:-sin detalle}"; exit 1; }
paso(){ printf '\n--- %s\n' "$1"; }
existe(){ [ -s "$1" ] || falla "$2" "no se creo o quedo vacio: $1"; }

printf 'Taller en el telefono: compilar y firmar un APK de prueba.\n'
printf 'Baja como 130 MB de paquetes y ocupa como 300 MB. Tarda unos minutos.\n'

paso "1/12 Termux"
command -v pkg >/dev/null || falla "1/12 Termux" "no encuentro el comando pkg: esto se corre dentro de Termux (version F-Droid o GitHub, no la de Play Store)"
LIBRE=$(df -k "$HOME" | awk 'NR==2{print $4}')
case "$LIBRE" in ''|*[!0-9]*) LIBRE=0 ;; esac
if [ "$LIBRE" -lt 900000 ]; then
  printf 'AVISO: quedan pocos MB libres (%s MB). openjdk solo ocupa como 250 MB.\n' "$((LIBRE/1024))"
fi
pasa "1/12 Termux detectado, arquitectura $(uname -m), libres $((LIBRE/1024)) MB"

paso "2/12 paquetes: openjdk-21 aapt aapt2 apksigner d8 zip unzip curl"
pkg update -y </dev/null >"$HOME/taller-pkg.log" 2>&1 || printf 'AVISO: pkg update fallo, sigo con las listas que ya hay\n'
# si quedaron paginas de manual sueltas de un zip/unzip viejo, dpkg se atora y no instala nada
if [ -n "${PREFIX:-}" ]; then
  rm -f "$PREFIX"/share/man/man1/funzip.1.gz "$PREFIX"/share/man/man1/unzip.1.gz "$PREFIX"/share/man/man1/unzipsfx.1.gz "$PREFIX"/share/man/man1/zipgrep.1.gz "$PREFIX"/share/man/man1/zipinfo.1.gz "$PREFIX"/share/man/man1/zip.1.gz "$PREFIX"/share/man/man1/zipcloak.1.gz "$PREFIX"/share/man/man1/zipnote.1.gz "$PREFIX"/share/man/man1/zipsplit.1.gz
fi
pkg install -y openjdk-21 aapt aapt2 apksigner d8 zip unzip </dev/null || printf 'AVISO: pkg install devolvio error, abajo reviso comando por comando\n'
command -v curl >/dev/null 2>&1 || pkg install -y curl </dev/null || printf 'AVISO: no se pudo instalar curl; sigo con el que haya\n'
if ! command -v javac >/dev/null 2>&1; then
  printf 'reintentando: borro las listas de apt, actualizo y vuelvo a instalar\n'
  rm -rf "${PREFIX:-/nonexistent}/var/lib/apt/lists"
  apt-get update </dev/null
  apt-get -o Dpkg::Options::=--force-overwrite -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold install -y openjdk-21 aapt aapt2 apksigner d8 zip unzip </dev/null || printf 'AVISO: el reintento tambien devolvio error\n'
fi
if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX/lib/jvm/java-21-openjdk/bin" ]; then
  case ":$PATH:" in
    *":$PREFIX/lib/jvm/java-21-openjdk/bin:"*) : ;;
    *) PATH="$PREFIX/lib/jvm/java-21-openjdk/bin:$PATH"; export PATH ;;
  esac
fi
falta=""
for b in java javac keytool aapt2 zipalign apksigner d8 zip unzip curl sha256sum; do
  command -v "$b" >/dev/null 2>&1 || falta="$falta $b"
done
[ -z "$falta" ] || falla "2/12 paquetes" "faltan estos comandos:$falta  (mira el detalle en ~/taller-pkg.log)"
pasa "2/12 estan java javac keytool aapt2 zipalign apksigner d8 zip unzip curl ($(java -version 2>&1 | head -1))"
# prueba de fuego: command -v no ve el desfase de bibliotecas; los binarios nativos si
if ! aapt2 version >/dev/null 2>&1; then
  printf 'AVISO: aapt2 no arranca (le faltan bibliotecas en este Termux). Pruebo un upgrade y, si sigue igual, el paso 7 lo hago con aapt.\n'
  pkg upgrade -y </dev/null || printf 'AVISO: pkg upgrade devolvio error\n'
  aapt2 version >/dev/null 2>&1 && pasa "2/12 despues del upgrade aapt2 ya arranca" || printf 'AVISO: aapt2 sigue sin arrancar; en el paso 7 uso aapt (el viejo)\n'
fi
if ! zipalign 2>&1 | grep -q 'Zip alignment'; then
  printf 'AVISO: zipalign no arranca; el paso 9 se salta y el APK queda sin alinear (se instala igual).\n'
fi

paso "3/12 android.jar (la libreria del sistema Android que piden aapt2 y javac)"
mkdir -p "$SDK" "$T/src" "$T/classes" "$T/dex"
if [ -s "$JAR" ] && [ "$(stat -c %s "$JAR")" -gt 1000000 ]; then
  printf 'ya estaba: %s\n' "$JAR"
else
  printf 'descargando 64 MB de dl.google.com ...\n'
  curl -fL --retry 2 -o "$SDK/plat.zip" "$ZIPURL" </dev/null || falla "3/12 android.jar" "no pude bajar $ZIPURL (revisa wifi o datos)"
  unzip -o -j "$SDK/plat.zip" 'android-35/android.jar' -d "$SDK" </dev/null >/dev/null || falla "3/12 android.jar" "el zip que bajo no traia android-35/android.jar"
  rm -f "$SDK/plat.zip"
fi
existe "$JAR" "3/12 android.jar"
[ "$(stat -c %s "$JAR")" -gt 1000000 ] || falla "3/12 android.jar" "android.jar quedo incompleto"
pasa "3/12 android.jar listo ($(du -h "$JAR" | cut -f1))"

paso "4/12 fuentes: AndroidManifest.xml y Main.java"
rm -rf "$T/classes" "$T/dex" "$T/base.apk" "$T/alineado.apk" "$T/firmado.apk"
mkdir -p "$T/src" "$T/classes" "$T/dex"
cat > "$T/src/AndroidManifest.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.instinct.prueba">
  <application android:label="Prueba taller">
    <activity android:name=".Main" android:exported="true">
      <intent-filter>
        <action android:name="android.intent.action.MAIN" />
        <category android:name="android.intent.category.LAUNCHER" />
      </intent-filter>
    </activity>
  </application>
</manifest>
XML
cat > "$T/src/Main.java" <<'JAVA'
package com.instinct.prueba;

import android.app.Activity;
import android.os.Bundle;
import android.widget.TextView;

public class Main extends Activity {
  @Override
  protected void onCreate(Bundle b) {
    super.onCreate(b);
    TextView t = new TextView(this);
    t.setTextSize(22);
    t.setPadding(60, 200, 60, 60);
    t.setText("Compilado y firmado dentro del telefono.\n\n" + new java.util.Date());
    setContentView(t);
  }
}
JAVA
existe "$T/src/AndroidManifest.xml" "4/12 fuentes"
existe "$T/src/Main.java" "4/12 fuentes"
pasa "4/12 fuentes escritas"

paso "5/12 javac: Main.java a Main.class"
javac -encoding UTF-8 -source 11 -target 11 -classpath "$JAR" -d "$T/classes" "$T/src/Main.java" </dev/null 2>"$T/javac.log" || falla "5/12 javac" "$(tail -3 "$T/javac.log")"
existe "$T/classes/com/instinct/prueba/Main.class" "5/12 javac"
pasa "5/12 javac compilo Main.class"

paso "6/12 d8: Main.class a classes.dex"
d8 --min-api 21 --lib "$JAR" --output "$T/dex" "$T/classes/com/instinct/prueba/Main.class" </dev/null 2>"$T/d8.log" || falla "6/12 d8" "$(tail -3 "$T/d8.log")"
existe "$T/dex/classes.dex" "6/12 d8"
pasa "6/12 d8 genero classes.dex ($(stat -c %s "$T/dex/classes.dex") bytes)"

paso "7/12 empaquetar el manifiesto (aapt2 y, si falla, aapt)"
if aapt2 link -o "$T/base.apk" --manifest "$T/src/AndroidManifest.xml" -I "$JAR" --min-sdk-version 21 --target-sdk-version 34 --version-code 1 --version-name 1.0 </dev/null 2>"$T/aapt2.log"; then
  pasa "7/12 aapt2 armo base.apk"
else
  printf 'AVISO: aapt2 no pudo (%s); lo intento con aapt\n' "$(tail -1 "$T/aapt2.log")"
  aapt package -f -M "$T/src/AndroidManifest.xml" -I "$JAR" -F "$T/base.apk" --min-sdk-version 21 --target-sdk-version 34 --version-code 1 --version-name 1.0 </dev/null 2>"$T/aapt.log" || falla "7/12 empaquetar" "$(tail -3 "$T/aapt.log")"
  pasa "7/12 aapt armo base.apk"
fi
existe "$T/base.apk" "7/12 empaquetar"

paso "8/12 meter classes.dex dentro del apk"
( cd "$T/dex" && zip -q -j "$T/base.apk" classes.dex </dev/null ) || falla "8/12 meter dex" "zip fallo"
unzip -l "$T/base.apk" </dev/null | grep -q 'classes.dex' || falla "8/12 meter dex" "el apk no trae classes.dex"
pasa "8/12 el apk ya trae las clases"

paso "9/12 zipalign"
if zipalign -f -p 4 "$T/base.apk" "$T/alineado.apk" </dev/null 2>"$T/zipalign.log" && zipalign -c -p 4 "$T/alineado.apk" </dev/null; then
  pasa "9/12 alineado"
else
  cp "$T/base.apk" "$T/alineado.apk"
  printf 'AVISO: zipalign no sirve en este Termux (%s); sigo sin alinear\n' "$(tail -1 "$T/zipalign.log" 2>/dev/null)"
  pasa "9/12 sin alinear (se instala igual)"
fi

paso "10/12 llave de firma"
if [ -s "$KS" ] && [ -s "$PWF" ]; then
  printf 'reuso la llave que ya existia: %s\n' "$KS"
else
  head -c 32 /dev/urandom | base64 | tr -d '\n=+/' | cut -c1-24 > "$PWF"
  chmod 600 "$PWF"
  PASS="$(cat "$PWF")"
  keytool -genkeypair -keystore "$KS" -storetype PKCS12 -storepass "$PASS" -keypass "$PASS" \
    -alias prueba -keyalg RSA -keysize 2048 -validity 10950 \
    -dname "CN=Prueba Taller,O=Instinct,C=MX" </dev/null 2>"$T/keytool.log" || falla "10/12 llave" "$(tail -3 "$T/keytool.log")"
fi
existe "$KS" "10/12 llave"
PASS="$(cat "$PWF")"
pasa "10/12 llave en $KS (no borres ese archivo ni el .pass: sin ellos la app no se puede actualizar)"

paso "11/12 apksigner sign"
apksigner sign --ks "$KS" --ks-key-alias prueba --ks-pass "pass:$PASS" --key-pass "pass:$PASS" \
  --out "$T/firmado.apk" "$T/alineado.apk" </dev/null 2>"$T/sign.log" || falla "11/12 apksigner sign" "$(tail -3 "$T/sign.log")"
existe "$T/firmado.apk" "11/12 apksigner sign"
pasa "11/12 firmado"

paso "12/12 verificacion"
apksigner verify --verbose "$T/firmado.apk" </dev/null >"$T/verify.log" 2>&1 || falla "12/12 verificacion" "$(tail -3 "$T/verify.log")"
grep -q '^Verifies' "$T/verify.log" || falla "12/12 verificacion" "apksigner no dijo Verifies"
grep -q 'Verified using v2 scheme (APK Signature Scheme v2): true' "$T/verify.log" || falla "12/12 verificacion" "el apk no quedo firmado con el esquema v2"
TAM="$(stat -c %s "$T/firmado.apk")"
SHA="$(sha256sum "$T/firmado.apk" | cut -d' ' -f1)"
NOMBRE="$(aapt dump badging "$T/firmado.apk" 2>/dev/null | head -1)"
printf '\n===== TODO SALIO =====\n'
printf 'apk     : %s\n' "$T/firmado.apk"
printf 'tamano  : %s bytes\n' "$TAM"
printf 'sha256  : %s\n' "$SHA"
printf 'paquete : %s\n' "$NOMBRE"
printf 'firma   : v1 si, v2 si\n'
printf '\npara instalarlo: termux-open --content-type application/vnd.android.package-archive "%s"\n' "$T/firmado.apk"
