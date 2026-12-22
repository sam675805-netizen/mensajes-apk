set -u
DEBIAN_FRONTEND=noninteractive
APT_LISTCHANGES_FRONTEND=none
export DEBIAN_FRONTEND APT_LISTCHANGES_FRONTEND

T="$HOME/taller-apk"
SDK="$T/sdk"
JAR="$SDK/android.jar"
LLAVE="$T/prueba.jks"
PWF="$T/prueba.pass"
TRAB="$T/_trabajo"
SALIDA="$HOME/apks"
REG="$HOME/.construir-apk/proyectos"
ZIPURL="https://dl.google.com/android/repository/platform-35_r02.zip"
ZIPALT="https://dl.google.com/android/repository/platform-36_r02.zip"
MIN=21
TARGET=34
VC=1
VN=1.0

OKS=(); INST=(); REP=(); SALT=(); FALL=()
anota(){ local lista="$1"; shift; eval "$lista+=(\"\$*\")"; }
si(){ printf 'OK    %s\n' "$1"; anota OKS "$1"; }
no(){ printf 'FALLA %s  (%s)\n' "$1" "${2:-sin detalle}"; anota FALL "$1: ${2:-sin detalle}"; }
salta(){ printf 'SALTO %s  (%s)\n' "$1" "${2:-}"; anota SALT "$1: ${2:-}"; }
paso(){ printf '\n--- %s\n' "$1"; }
notifica(){ if [ ! -t 0 ] && command -v termux-notification >/dev/null 2>&1; then termux-notification --title "$1" --content "${2:-}" >/dev/null 2>&1 || true; fi; }

instala_paquete(){
  if command -v pkg >/dev/null 2>&1; then
    pkg install -y "$1" </dev/null >/dev/null 2>&1 && return 0
  fi
  apt-get -o Dpkg::Options::=--force-overwrite install -y "$1" </dev/null >/dev/null 2>&1
}

paquete_de_simbolo(){
  case "$1" in
    *_ZN3fmt*|*vformat*|*fmt3*) echo fmt ;;
    *protobuf*|*ReadCord*|*ZeroCopyInputStream*) echo libprotobuf ;;
    *absl*) echo abseil-cpp ;;
    *zopfli*) echo libzopfli ;;
    *png*|*png_*) echo libpng ;;
    *expat*) echo libexpat ;;
    *__cxa*|*_ZNSt3__1*|*libc++*) echo libc++ ;;
    *inflate*|*deflate*) echo zlib ;;
    *) echo "" ;;
  esac
}

# devuelve 0 si el comando arranca; si falla por simbolo, intenta reparar e reintentar
arranca(){
  local texto=""
  if [ "${1:-}" = "--texto" ]; then texto="$2"; shift 2; fi
  local nombre="$1"; shift
  if [ -n "$texto" ]; then
    "$@" 2>&1 | grep -q "$texto" && return 0
  else
    "$@" >/dev/null 2>&1 && return 0
  fi
  local salida
  salida="$("$@" 2>&1 | head -3)"
  case "$salida" in
    *"cannot locate symbol"*|*"CANNOT LINK EXECUTABLE"*|*"library \""*"not found"*)
      local pkg
      pkg="$(paquete_de_simbolo "$salida")"
      if [ -n "$pkg" ]; then
        printf 'REPARO: %s no arranca (%s); instalo %s y reintento\n' "$nombre" "$(printf '%s' "$salida" | head -1)" "$pkg"
        instala_paquete "$pkg" && anota REP "$nombre: instale $pkg"
        "$@" >/dev/null 2>&1 && { printf 'REPARO: %s ya arranca\n' "$nombre"; return 0; }
      fi
      printf 'REPARO: %s sigue sin arrancar; pruebo un upgrade general\n' "$nombre"
      if command -v pkg >/dev/null 2>&1; then pkg upgrade -y </dev/null >/dev/null 2>&1 && anota REP "$nombre: pkg upgrade -y"; fi
      "$@" >/dev/null 2>&1 && { printf 'REPARO: %s ya arranca tras el upgrade\n' "$nombre"; return 0; }
      ;;
  esac
  return 1
}

# se asegura de que el comando exista; si falta, instala el paquete
asegura(){
  local cmd="$1" pkg="$2"
  command -v "$cmd" >/dev/null 2>&1 && return 0
  printf 'INSTALO: falta %s; instalo %s\n' "$cmd" "$pkg"
  instala_paquete "$pkg" && anota INST "$cmd ($pkg)"
  command -v "$cmd" >/dev/null 2>&1
}

if [ "$0" != "$HOME/construir-apk.sh" ] && [ -f "$0" ]; then
  cp "$0" "$HOME/construir-apk.sh" 2>/dev/null && chmod 700 "$HOME/construir-apk.sh" 2>/dev/null || true
fi

paso "0/10 doctor: herramientas"
mkdir -p "$T" "$SDK" "$TRAB" "$SALIDA" "$HOME/.construir-apk"
touch "$REG"
if ! command -v pkg >/dev/null 2>&1; then salta "sin pkg" "no es Termux: no puedo instalar nada, solo reparar con lo que haya"; fi
asegura java openjdk-21
asegura javac openjdk-21
asegura keytool openjdk-21
asegura aapt2 aapt2
asegura aapt aapt
asegura zipalign aapt
asegura apksigner apksigner
asegura d8 d8
asegura zip zip
asegura unzip unzip
asegura curl curl
if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX/lib/jvm/java-21-openjdk/bin" ]; then
  case ":$PATH:" in
    *":$PREFIX/lib/jvm/java-21-openjdk/bin:"*) : ;;
    *) PATH="$PREFIX/lib/jvm/java-21-openjdk/bin:$PATH"; export PATH ;;
  esac
fi
for par in "java:-version" "javac:-version" "aapt2:version" "apksigner:--version" "d8:--version"; do
  c="${par%%:*}"
  if command -v "$c" >/dev/null 2>&1; then
    arranca "$c" "$c" "${par#*:}" && si "$c arranca" || no "$c no arranca" "bibliotecas"
  else
    no "falta $c" "no lo pude instalar"
  fi
done
command -v zipalign >/dev/null 2>&1 && { arranca --texto 'Zip alignment' zipalign zipalign && si "zipalign arranca" || no "zipalign no arranca" "lo salto mas adelante"; }
command -v aapt >/dev/null 2>&1 && { arranca --texto 'Android Asset Packaging' aapt aapt version && si "aapt arranca" || no "aapt no arranca" "sin plan B para recursos"; }

if [ ! -s "$JAR" ]; then
  printf 'INSTALO: android.jar\n'
  if curl -fL --retry 2 -o "$SDK/plat.zip" "$ZIPURL" </dev/null >/dev/null 2>&1 && unzip -o -j "$SDK/plat.zip" 'android-35/android.jar' -d "$SDK" </dev/null >/dev/null 2>&1; then
    anota INST "android.jar"
  elif curl -fL --retry 2 -o "$SDK/plat.zip" "$ZIPALT" </dev/null >/dev/null 2>&1 && unzip -o -j "$SDK/plat.zip" 'android-36/android.jar' -d "$SDK" </dev/null >/dev/null 2>&1; then
    anota INST "android.jar (platform 36)"
  fi
  rm -f "$SDK/plat.zip"
fi
[ -s "$JAR" ] && si "android.jar listo" || no "android.jar" "no se pudo bajar"
if [ ! -s "$LLAVE" ] || [ ! -s "$PWF" ]; then
  head -c 32 /dev/urandom | base64 | tr -d '\n=+/' | cut -c1-24 > "$PWF"
  chmod 600 "$PWF"
  keytool -genkeypair -keystore "$LLAVE" -storetype PKCS12 -storepass "$(cat "$PWF")" -keypass "$(cat "$PWF")" \
    -alias prueba -keyalg RSA -keysize 2048 -validity 10950 \
    -dname "CN=Taller,O=Instinct,C=MX" </dev/null >/dev/null 2>&1 && anota INST "llave nueva en $LLAVE"
fi
PASS="$(cat "$PWF" 2>/dev/null || echo '')"
[ -s "$LLAVE" ] && si "llave lista" || no "llave" "no se pudo crear"

paso "1/10 origen del codigo"
ORIGEN="${1:-}"
if [ -z "$ORIGEN" ]; then
  N="$(grep -c . "$REG" 2>/dev/null || true)"
  [ -n "$N" ] || N=0
  if [ "$N" -eq 1 ]; then
    ORIGEN="$(head -1 "$REG")"
    printf 'uso el proyecto guardado: %s\n' "$ORIGEN"
  elif [ "$N" -gt 1 ]; then
    if [ -t 0 ]; then
      printf 'Hay varios proyectos guardados:\n'
      nl -ba "$REG"
      printf 'Cual? (numero) > '
      read -r NRO
      ORIGEN="$(sed -n "${NRO}p" "$REG")"
    else
      ORIGEN="$(tail -1 "$REG")"
      printf 'hay %s proyectos guardados; sin teclado uso el ultimo: %s\n' "$N" "$ORIGEN"
    fi
  else
    if [ -t 0 ]; then
      printf 'De donde sale el codigo? (carpeta, archivo .zip o URL de GitHub)\n> '
      read -r ORIGEN
    else
      no "origen" "no hay proyecto guardado y no hay teclado para preguntar"
    fi
  fi
fi
rm -rf "$TRAB"
mkdir -p "$TRAB/x"
MAN=""
if [ -n "$ORIGEN" ]; then
  case "$ORIGEN" in
    http://*|https://*)
      URL="$ORIGEN"
      case "$URL" in
        *github.com/*/*)
          REPO="$(printf '%s' "$URL" | sed -E 's#.*github\.com/([^/]+)/([^/#?]+).*#\1/\2#' | sed 's/\.git$//')"
          URL="https://codeload.github.com/$REPO/zip/refs/heads/${RAMA:-main}"
          ;;
      esac
      printf 'bajando %s\n' "$URL"
      curl -fL --retry 2 -o "$TRAB/fuente.zip" "$URL" </dev/null >/dev/null 2>&1 && unzip -q -o "$TRAB/fuente.zip" -d "$TRAB/x" </dev/null >/dev/null 2>&1 || no "bajar $URL" "no se pudo (si es privado, no lo cubro)"
      ;;
    *.zip)
      unzip -q -o "$ORIGEN" -d "$TRAB/x" </dev/null >/dev/null 2>&1 || no "descomprimir" "$ORIGEN"
      ;;
    *)
      [ -d "$ORIGEN" ] && cp -r "$ORIGEN"/. "$TRAB/x"/ 2>/dev/null || no "copiar" "no existe $ORIGEN"
      ;;
  esac
  MAN="$(find "$TRAB/x" -name AndroidManifest.xml -not -path '*/build/*' 2>/dev/null | awk '{print length, $0}' | sort -n | cut -d' ' -f2- | head -1)"
  [ -n "$MAN" ] && si "codigo en $(dirname "$MAN")" || no "AndroidManifest.xml" "no lo encontre en lo que me diste"
fi

RAIZ=""; PAQUETE=""; RES=""; ASSETS=""; BASE=""; GEN="$TRAB/gen"
if [ -n "$MAN" ]; then
  RAIZ="$(dirname "$MAN")"
  PAQUETE="$(sed -n 's/.*package="\([^"]*\)".*/\1/p' "$MAN" | head -1)"
  VCX="$(sed -n 's/.*android:versionCode="\([0-9][0-9]*\)".*/\1/p' "$MAN" | head -1)"
  VNX="$(sed -n 's/.*android:versionName="\([^"]*\)".*/\1/p' "$MAN" | head -1)"
  [ -n "$VCX" ] && VC="$VCX"
  [ -n "$VNX" ] && VN="$VNX"
  [ -d "$RAIZ/res" ] && RES="$RAIZ/res"
  [ -d "$RAIZ/assets" ] && ASSETS="$RAIZ/assets"
  printf 'proyecto: %s\npaquete : %s\nres     : %s\nassets  : %s\n' "$RAIZ" "${PAQUETE:-?}" "${RES:-ninguno}" "${ASSETS:-ninguno}"
  [ -n "$PAQUETE" ] && si "paquete $PAQUETE" || no "package=" "el manifiesto no lo dice"
fi

paso "2/10 recursos: R.java y apk base"
mkdir -p "$GEN"
if [ -n "$MAN" ] && [ -s "$JAR" ]; then
  BASE="$TRAB/base.apk"
  A_ARGS=()
  [ -n "$ASSETS" ] && A_ARGS=(-A "$ASSETS")
  HECHO=0
  if command -v aapt2 >/dev/null 2>&1; then
    if [ -n "$RES" ]; then
      aapt2 compile --dir "$RES" -o "$TRAB/res.zip" </dev/null >/dev/null 2>&1 || no "aapt2 compile" "$(aapt2 compile --dir "$RES" -o "$TRAB/res.zip" 2>&1 | head -1)"
      if [ -s "$TRAB/res.zip" ]; then
        aapt2 link -o "$BASE" --manifest "$MAN" -I "$JAR" -R "$TRAB/res.zip" --auto-add-overlay --java "$GEN" "${A_ARGS[@]+"${A_ARGS[@]}"}" --min-sdk-version "$MIN" --target-sdk-version "$TARGET" --version-code "$VC" --version-name "$VN" </dev/null >/dev/null 2>"$TRAB/aapt2l.log" && HECHO=1
      fi
    else
      aapt2 link -o "$BASE" --manifest "$MAN" -I "$JAR" --auto-add-overlay --java "$GEN" "${A_ARGS[@]+"${A_ARGS[@]}"}" --min-sdk-version "$MIN" --target-sdk-version "$TARGET" --version-code "$VC" --version-name "$VN" </dev/null >/dev/null 2>"$TRAB/aapt2l.log" && HECHO=1
    fi
    if [ "$HECHO" = 1 ]; then
      si "aapt2 armo base.apk"
    else
      MOTIVO="$(tail -1 "$TRAB/aapt2l.log" 2>/dev/null || true)"
      [ -n "$MOTIVO" ] || MOTIVO="no compilo los recursos"
      salta "aapt2 no pudo" "$MOTIVO"
    fi
  fi
  if [ "$HECHO" = 0 ]; then
    if command -v aapt >/dev/null 2>&1; then
      if [ -n "$RES" ]; then
        aapt package -f -M "$MAN" -S "$RES" -I "$JAR" -J "$GEN" "${A_ARGS[@]+"${A_ARGS[@]}"}" -F "$BASE" --min-sdk-version "$MIN" --target-sdk-version "$TARGET" --version-code "$VC" --version-name "$VN" </dev/null >/dev/null 2>"$TRAB/aapt.log" && HECHO=1
      else
        aapt package -f -M "$MAN" -I "$JAR" -J "$GEN" "${A_ARGS[@]+"${A_ARGS[@]}"}" -F "$BASE" --min-sdk-version "$MIN" --target-sdk-version "$TARGET" --version-code "$VC" --version-name "$VN" </dev/null >/dev/null 2>"$TRAB/aapt.log" && HECHO=1
      fi
      [ "$HECHO" = 1 ] && si "aapt (el viejo) armo base.apk" || no "aapt tampoco pudo" "$(tail -2 "$TRAB/aapt.log" 2>/dev/null)"
    else
      no "empaquetar" "ni aapt2 ni aapt sirven"
    fi
  fi
else
  salta "empaquetar" "sin manifiesto o sin android.jar"
fi
[ -s "$BASE" ] && si "base.apk existe" || salta "base.apk" "no se armo"

paso "3/10 javac"
CLASSES="$TRAB/classes"
mkdir -p "$CLASSES"
if [ -n "$RAIZ" ] && command -v javac >/dev/null 2>&1 && [ -s "$JAR" ]; then
  CP="$JAR"
  for j in "$RAIZ"/libs/*.jar "$RAIZ"/*.jar; do [ -f "$j" ] && CP="$CP:$j"; done
  NF="$(find "$TRAB/x" "$GEN" -name '*.java' -not -path '*/build/*' 2>/dev/null | wc -l)"
  if [ "$NF" -gt 0 ]; then
    if find "$TRAB/x" "$GEN" -name '*.java' -not -path '*/build/*' -print0 2>/dev/null | xargs -0 javac -encoding UTF-8 -source 11 -target 11 -classpath "$CP" -d "$CLASSES" 2>"$TRAB/javac.log"; then
      si "javac compilo $(find "$CLASSES" -name '*.class' | wc -l) clases"
    else
      no "javac" "$(grep -m1 'error:' "$TRAB/javac.log" | cut -c1-160)"
    fi
  else
    salta "javac" "no hay archivos .java"
  fi
else
  salta "javac" "sin proyecto, sin javac o sin android.jar"
fi

paso "4/10 d8"
DEX="$TRAB/dex"
mkdir -p "$DEX"
if find "$CLASSES" -name '*.class' 2>/dev/null | grep -q . && command -v d8 >/dev/null 2>&1; then
  if find "$CLASSES" -name '*.class' -print0 | xargs -0 d8 --min-api "$MIN" --lib "$JAR" --output "$DEX" 2>"$TRAB/d8.log"; then
    si "d8 genero $(ls "$DEX" | grep -c '\.dex$') dex"
  else
    no "d8" "$(head -2 "$TRAB/d8.log" | tr '\n' ' ' | cut -c1-160)"
  fi
else
  salta "d8" "sin clases compiladas"
fi

paso "5/10 dex y bibliotecas dentro del apk"
if [ -s "$BASE" ] && ls "$DEX"/*.dex >/dev/null 2>&1; then
  ( cd "$DEX" && zip -q -j "$BASE" classes*.dex </dev/null ) && unzip -l "$BASE" </dev/null | grep -q 'classes.dex' && si "dex dentro del apk" || no "meter dex" "zip fallo"
  NATIVAS=0
  for dir in "$RAIZ/jniLibs" "$RAIZ/lib" "$RAIZ/src/main/jniLibs"; do
    [ -d "$dir" ] || continue
    for abi in "$dir"/*/; do
      [ -d "$abi" ] || continue
      b="$(basename "$abi")"
      ls "$abi"*.so >/dev/null 2>&1 || continue
      mkdir -p "$TRAB/nativas/lib/$b"
      cp "$abi"*.so "$TRAB/nativas/lib/$b/" 2>/dev/null || true
      NATIVAS=1
    done
  done
  if [ "$NATIVAS" = 1 ]; then
    ( cd "$TRAB/nativas" && zip -q -r "$BASE" lib </dev/null ) && si "meti .so ya compiladas" || no "meter .so" "zip fallo"
    salta "compilar C/C++" "no compilo codigo nativo; solo meto .so que ya vengan hechas"
  fi
else
  salta "armar apk" "sin base.apk o sin dex"
fi

paso "6/10 zipalign"
ALINEADO="$TRAB/alineado.apk"
if [ -s "$BASE" ]; then
  if command -v zipalign >/dev/null 2>&1 && zipalign -f -p 4 "$BASE" "$ALINEADO" </dev/null 2>"$TRAB/zipalign.log" && zipalign -c -p 4 "$ALINEADO" </dev/null; then
    si "alineado"
  else
    cp "$BASE" "$ALINEADO"
    salta "zipalign" "no sirve aqui; sigo sin alinear"
  fi
else
  salta "zipalign" "sin apk base"
fi

paso "7/10 firmar"
FINAL=""
if [ -s "$ALINEADO" ] && [ -s "$LLAVE" ] && command -v apksigner >/dev/null 2>&1 && [ -n "$PAQUETE" ]; then
  NOMBRE="$(printf '%s' "$PAQUETE" | tr '.' '_')-v$VC.apk"
  FINAL="$SALIDA/$NOMBRE"
  if apksigner sign --ks "$LLAVE" --ks-key-alias prueba --ks-pass "pass:$PASS" --key-pass "pass:$PASS" --out "$FINAL" "$ALINEADO" </dev/null 2>"$TRAB/sign.log"; then
    if apksigner verify --verbose "$FINAL" </dev/null >"$TRAB/verify.log" 2>&1; then
      V1="no"; V2="no"
      grep -q 'Verified using v1 scheme (JAR signing): true' "$TRAB/verify.log" && V1="si"
      grep -q 'Verified using v2 scheme (APK Signature Scheme v2): true' "$TRAB/verify.log" && V2="si"
      si "firmado y verificado (v1: $V1, v2: $V2)"
      grep -qxF "$ORIGEN" "$REG" 2>/dev/null || printf '%s\n' "$ORIGEN" >> "$REG"
    else
      no "verificar firma" "$(tail -2 "$TRAB/verify.log")"
    fi
  else
    no "firmar" "$(tail -2 "$TRAB/sign.log")"
  fi
else
  salta "firmar" "sin apk alineado, sin llave o sin apksigner"
fi

paso "8/10 atajo en la pantalla de inicio"
mkdir -p "$HOME/.shortcuts"
cat > "$HOME/.shortcuts/construir-apk" <<'ATAJO'
#!/data/data/com.termux/files/usr/bin/bash
# Termux:Widget - construye el APK del proyecto guardado, sin preguntar nada
exec bash "$HOME/construir-apk.sh"
ATAJO
chmod 700 "$HOME/.shortcuts/construir-apk"
[ -x "$HOME/.shortcuts/construir-apk" ] && si "atajo en ~/.shortcuts/construir-apk" || no "atajo" "no pude crearlo"
if command -v pm >/dev/null 2>&1 && pm list packages </dev/null 2>/dev/null | grep -q 'com.termux.widget'; then
  printf 'Termux:Widget ya esta instalado. Para el boton: manten pulsada la pantalla de inicio, elige Widgets, busca Termux:Widget y arrastra "construir-apk".\n'
  si "Termux:Widget instalado; falta arrastrar el widget"
else
  printf 'Termux:Widget NO esta instalado. Bajalo gratis de https://f-droid.org/packages/com.termux.widget/ (o https://github.com/termux/termux-widget/releases).\n'
  salta "Termux:Widget" "no esta instalado; el atajo igual sirve con: bash ~/.shortcuts/construir-apk"
fi

paso "9/10 parte final"
printf '\n===== PARTE =====\n'
printf 'SALIO (%s):\n' "${#OKS[@]}"
for x in "${OKS[@]+"${OKS[@]}"}"; do printf '  + %s\n' "$x"; done
printf 'INSTALE (%s):\n' "${#INST[@]}"
for x in "${INST[@]+"${INST[@]}"}"; do printf '  + %s\n' "$x"; done
printf 'REPARE (%s):\n' "${#REP[@]}"
for x in "${REP[@]+"${REP[@]}"}"; do printf '  + %s\n' "$x"; done
printf 'SALTE (%s):\n' "${#SALT[@]}"
for x in "${SALT[@]+"${SALT[@]}"}"; do printf '  - %s\n' "$x"; done
printf 'FALLO (%s):\n' "${#FALL[@]}"
for x in "${FALL[@]+"${FALL[@]}"}"; do printf '  - %s\n' "$x"; done
if [ -n "$FINAL" ] && [ -s "$FINAL" ]; then
  TAM="$(stat -c %s "$FINAL")"
  SHA="$(sha256sum "$FINAL" | cut -d' ' -f1)"
  printf '\nAPK: %s\n' "$FINAL"
  printf 'paquete: %s   versionCode: %s   versionName: %s\n' "$PAQUETE" "$VC" "$VN"
  printf 'tamano : %s bytes\nsha256 : %s\n' "$TAM" "$SHA"
else
  printf '\nNO HAY APK. Revisa arriba que fallo.\n'
  notifica "Construccion fallida" "${FALL[0]:-ver el parte}"
fi

paso "10/10 instalar"
if [ -n "$FINAL" ] && [ -s "$FINAL" ]; then
  if [ -t 0 ]; then
    printf 'Instalarlo ahora? (s/n) '
    read -r RESP
    case "${RESP:-n}" in
      s|S|si|Si|SI) termux-open --content-type application/vnd.android.package-archive "$FINAL" && si "abri el instalador" ;;
      *) printf 'no lo instale. Queda en %s\n' "$FINAL" ;;
    esac
  elif command -v termux-open >/dev/null 2>&1; then
    termux-open --content-type application/vnd.android.package-archive "$FINAL" && si "abri el instalador"
    notifica "APK listo: $PAQUETE" "v$VC, $(stat -c %s "$FINAL") bytes"
  else
    printf 'sin teclado y sin termux-open; el APK queda en %s\n' "$FINAL"
  fi
fi
