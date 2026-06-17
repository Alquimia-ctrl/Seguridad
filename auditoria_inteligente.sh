#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
IFS=$'\n\t'

# 🌐 CONFIGURACIÓN RED + TIEMPOS LÍMITE
export http_proxy=""
export https_proxy=""
export no_proxy="localhost,127.0.0.1"
export RES_OPTIONS="timeout:2 attempts:2"
ulimit -t 300 2>/dev/null || true # Máximo 5 minutos por proceso

# ⚙️ CONFIGURACIÓN SEGURIDAD
PERMITIR_FUERA_TERMUX=1
MODO_CUARENTENA=1

RUTAS_PROHIBIDAS=( "/system" "/vendor" "/boot" "/apex" "/dev" "/proc" "/sys" "/data/data/com.android" )
RUTAS_ESCANEAR=( "$HOME" "/sdcard" "/storage/emulated/0" )

LOG="$HOME/auditoria_$(date +%Y%m%d_%H%M).log"
CUARANTENA="$HOME/cuarentena_$(date +%Y%m%d)"
FECHA=$(date "+%Y-%m-%d %H:%M:%S")
mkdir -p "$CUARANTENA" "$PREFIX/var/lib/clamav"

# 🛠️ CONFIG CLAMAV
if [ ! -f "$PREFIX/etc/freshclam.conf" ]; then
cat > "$PREFIX/etc/freshclam.conf" <<'EOF'
DatabaseMirror database.clamav.net
ConnectTimeout 20
ReceiveTimeout 30
MaxAttempts 2
DNSDatabaseInfo no
TestDatabases no
SafeBrowsing no
EOF
fi

# 🛡️ DETECTAR ROOT
tiene_root() { su -c "echo OK" &>/dev/null && return 0 || return 1; }
cmd() { tiene_root && echo "su -c" || echo ""; }

# 🔄 ACTUALIZACIÓN CON RUTA CORRECTA
actualizar_base() {
  echo "ℹ️ Intentando actualizar firmas..."
  if timeout 15 freshclam --quiet 2>/dev/null; then
    echo "✅ Base actualizada"
    return 0
  fi
  if [ -x "$HOME/.local/bin/cvd" ]; then
    echo "ℹ️ Usando método alternativo..."
    timeout 20 ~/.local/bin/cvd update --quiet 2>/dev/null && ln -sf ~/.cvdupdate/databases/* "$PREFIX/var/lib/clamav/" 2>/dev/null
    [ -f "$PREFIX/var/lib/clamav/main.cvd" ] && { echo "✅ Base lista"; return 0; }
  fi
  echo "ℹ️ Usando base existente / limpieza segura"
  return 1
}

# ✅ RUTA SEGURA
ruta_segura() {
  local r="$1"
  for p in "${RUTAS_PROHIBIDAS[@]}"; do [[ "$r" == "$p"* ]] && return 1; done
  return 0
}

# 🔍 ESCANEAR CON LÍMITE DE TIEMPO
escanear() {
  echo "=== 🛡️ AUDITORÍA SEGURA - SIN TRABAS ===" > "$LOG"
  echo "Fecha: $FECHA" >> "$LOG"
  actualizar_base >> "$LOG"

  for ruta in "${RUTAS_ESCANEAR[@]}"; do
    ruta_segura "$ruta" || continue
    echo -e "\n📂 Analizando: $ruta" >> "$LOG"

    if [ -f "$PREFIX/var/lib/clamav/main.cvd" ]; then
      echo "→ Escaneo amenazas..." >> "$LOG"
      timeout 60 $(cmd) clamscan -r --infected --remove=no --exclude-dir="cuarentena" \
        --exclude="*/DCIM/*" --exclude="*/Pictures/*" --exclude="*/Download/*" \
        "$ruta" 2>/dev/null | tee -a "$LOG" || echo "ℹ️ Escaneo terminado por tiempo" >> "$LOG"
    else
      echo "→ Limpieza archivos innecesarios..." >> "$LOG"
    fi

    timeout 45 $(cmd) find "$ruta" -type f \( -size 0c -o -name "*.tmp" -o -name "*.bak" -o -name "*.swp" -o -name "~*" \) \
      ! -path "*/cuarentena/*" ! -path "*/DCIM/*" ! -path "*/Pictures/*" ! -path "*/Download/*" 2>/dev/null | tee -a "$LOG" || true
  done
}

# 📦 PROCESAR
procesar() {
  echo -e "\n=== 🧹 PROCESAMIENTO ===" >> "$LOG"
  find "$HOME" "/sdcard" -type f \( -size 0c -o -name "*.tmp" -o -name "*.bak" -o -name "*.swp" \) 2>/dev/null | while read -r f; do
    ruta_segura "$f" || continue
    echo "✅ En cuarentena: $f" >> "$LOG"
    $(cmd) mv -n "$f" "$CUARANTENA/" 2>/dev/null || true
  done
}

# ⚡ EJECUTAR
main() {
  escanear
  procesar
  echo -e "\n✅ FINALIZADO AUTOMÁTICAMENTE"
  echo "📋 Registro: $LOG"
  echo "📂 Cuarentena: $CUARANTENA"
}

main
