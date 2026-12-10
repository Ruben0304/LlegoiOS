#!/usr/bin/env bash
# Genera el paquete Swift de LlegoShared para la app iOS.
# Uso: scripts/build-shared.sh [Debug|Release]   (por defecto Debug)
# El resultado se copia a shared/SwiftPackage/Current, la ruta fija que usa el proyecto de Xcode:
# así la configuración de la app (Debug o Release) decide qué binario de Kotlin se enlaza.
# Ruta de LlegoShared: variable LLEGO_SHARED_DIR o ../LlegoShared respecto a la raíz de este repo.
set -euo pipefail

CONFIG="${1:-Debug}"
if [[ "$CONFIG" != "Debug" && "$CONFIG" != "Release" ]]; then
  echo "Error: la configuración debe ser Debug o Release (recibido: '$CONFIG')." >&2
  exit 1
fi

# Raíz de este repo, calculada desde la ubicación del script (no desde el cwd).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SHARED_DIR="${LLEGO_SHARED_DIR:-$REPO_DIR/../LlegoShared}"

if [[ ! -d "$SHARED_DIR" ]]; then
  echo "Error: no se encuentra el directorio de LlegoShared: $SHARED_DIR" >&2
  echo "Clónalo al lado de LlegoiOS o define LLEGO_SHARED_DIR con su ruta." >&2
  exit 1
fi

# Gradle 8.14 no corre sobre JDK 25: sin JAVA_HOME (p. ej. en la acción previa de Xcode) se usa un JDK 21.
if [[ -z "${JAVA_HOME:-}" && -x /usr/libexec/java_home ]]; then
  JAVA_HOME="$(/usr/libexec/java_home -v 21 2>/dev/null || true)"
  [[ -n "$JAVA_HOME" ]] && export JAVA_HOME
fi

cd "$SHARED_DIR"
./gradlew ":shared:export${CONFIG}SwiftPackage" --console=plain

# rsync -a conserva las fechas: si Kotlin no cambió, Xcode no recompila el paquete.
mkdir -p shared/SwiftPackage/Current
rsync -a --delete "shared/SwiftPackage/${CONFIG}/" shared/SwiftPackage/Current/

echo "Paquete Swift (${CONFIG}) listo en: $SHARED_DIR/shared/SwiftPackage/Current"
