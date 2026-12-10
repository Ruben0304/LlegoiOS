#!/usr/bin/env bash
# Genera el paquete Swift de LlegoShared para la app iOS.
# Uso: scripts/build-shared.sh [Debug|Release]   (por defecto Debug)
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

cd "$SHARED_DIR"
./gradlew ":shared:export${CONFIG}SwiftPackage" --console=plain

echo "Paquete Swift generado en: $SHARED_DIR/shared/SwiftPackage/${CONFIG}"
