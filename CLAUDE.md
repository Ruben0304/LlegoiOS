# LlegoiOS - Guía Técnica

Aplicación de delivery y e-commerce construida con SwiftUI que conecta usuarios con tiendas locales.

## 📋 Stack Tecnológico

- **Framework**: SwiftUI (iOS 18+)
- **Lenguaje**: Swift 5.9+
- **API Cliente**: Apollo iOS 2.4.0 (upstream, versión exacta) (GraphQL)
- **Cache**: SQLite (ApolloSQLite)
- **Pagos**: Stripe iOS SDK
- **Backend**: GraphQL API (Railway)

## 🏗️ Arquitectura

**Patrón**: MVVM + Repository

```
View (SwiftUI)
  ↓
ViewModel (@MainActor)
  ↓
Repository
  ↓
ApolloClient → GraphQL Backend
```

## 📁 Estructura del Proyecto

```
LlegoiOS/
├── iOSApp.swift                    # Entry point
├── ContentView.swift               # Main TabView navigation
├── GraphQL/                        # Apollo generated code
│   ├── Schema/
│   └── Operations/
├── network/                        # Network layer
│   ├── ApolloClientManager.swift
│   ├── ApolloInterceptors.swift
│   └── StripeConfig.swift
├── helpers/                        # Shared utilities
│   ├── AuthManager.swift          # Authentication state (@MainActor)
│   ├── BranchTypeManager.swift    # Branch type filtering (@MainActor)
│   ├── CartManager.swift          # Shopping cart state
│   ├── FavoritesManager.swift     # Favorites management
│   ├── LocationManager.swift      # Device location
│   ├── UserLocationManager.swift  # User location selection
│   ├── PaymentManager.swift       # Stripe payments
│   ├── OrderManager.swift         # Order tracking
│   ├── ImageCache.swift           # Image caching
│   ├── KeychainHelper.swift       # Secure storage
│   └── OnboardingHelper.swift     # Onboarding state
├── models/                         # UI data models
│   ├── Models.swift               # Product, Store, etc.
│   ├── ChatMessage.swift
│   ├── PaymentMethod.swift
│   └── PaymentIntentResponse.swift
├── ui/
│   ├── screens/                   # Main screens (MVVM)
│   │   ├── Home/
│   │   ├── Auth/                  # Login, Register
│   │   ├── Product/
│   │   │   ├── List/             # ProductListView + ViewModel + Repository
│   │   │   └── Detail/           # ProductDetailView + ViewModel + Repository
│   │   ├── Store/
│   │   │   ├── List/             # StoreListView + ViewModel + Repository
│   │   │   └── Detail/           # StoreDetailView + ViewModel + Repository
│   │   ├── Order/
│   │   │   └── Detail/           # OrderDetailView + ViewModel + Repository
│   │   ├── Map/                   # MapView + ViewModel + Repository
│   │   ├── Profile/               # ProfileView + ViewModel + Repository
│   │   ├── ConversationalSearch/  # AI search
│   │   ├── Onboarding/
│   │   ├── PlansAndPricing/
│   │   ├── Tutorials/
│   │   └── Wallet/
│   ├── sheets/                    # Modal sheets
│   │   ├── Cart/                 # CartView + ViewModel + Repository
│   │   └── Favorites/            # FavoritesView + ViewModel + Repository
│   ├── components/                # Reusable components
│   │   ├── atoms/                # Basic UI elements
│   │   ├── molecules/            # Composite components
│   │   ├── organisms/            # Complex sections
│   │   ├── animations/           # Lottie animations
│   │   ├── skeletons/            # Loading skeletons
│   │   ├── shapes/               # Custom shapes
│   │   └── background/           # Background components
│   └── theme/                     # Design system
│       ├── Theme.swift
│       └── shapes/
└── resources/                      # Static assets

Archivos raíz:
├── schema.graphqls                 # GraphQL schema
├── apollo-codegen-config.json      # Apollo CLI config
├── *.graphql                       # GraphQL operations
└── apollo-ios-cli                  # Code generation CLI
```

## 📚 Documentación Detallada

### Configuración y Setup
- **[GraphQL Setup](docs/GRAPHQL_SETUP.md)** - Apollo iOS, schema, queries, code generation
- **[Concurrency Patterns](docs/CONCURRENCY_PATTERNS.md)** - Main Actor, Task, Sendable

### Arquitectura y Patrones
- **[MVVM + Repository](docs/MVVM_REPOSITORY_PATTERN.md)** - Patrón arquitectónico, ejemplos completos
- **[Design System](docs/DESIGN_SYSTEM.md)** - Colores, componentes, Atomic Design

## ⚡ Flujo de Trabajo Rápido

### Crear una Nueva Pantalla

1. **Crear carpeta**: `ui/screens/[NombrePantalla]/`
2. **Crear archivos**:
   - `[NombrePantalla]View.swift`
   - `[NombrePantalla]ViewModel.swift`
   - `[NombrePantalla]Repository.swift` (si necesita datos)
3. **Query GraphQL** (si necesario):
   - Crear archivo `.graphql` en raíz
   - Ejecutar: `./apollo-ios-cli generate`
4. **Implementar patrón MVVM** (ver [MVVM_REPOSITORY_PATTERN.md](docs/MVVM_REPOSITORY_PATTERN.md))

### Generar Código Apollo

```bash
# Desde la raíz del proyecto
./apollo-ios-cli generate
```

Ejecutar cada vez que:
- Creas/modificas archivos `.graphql`
- Actualizas `schema.graphqls`

## 🎨 Sistema de Diseño

### Colores Principales

```swift
Color.llegoPrimary      // Dark teal #023133
Color.llegoSecondary    // Warm beige #E1C78E
Color.llegoAccent       // Light green #B2D69A
Color.llegoBackground   // Light gray #F3F3F3
```

### Componentes (Atomic Design)

- **Atoms**: `ui/components/atoms/` - Elementos básicos
- **Molecules**: `ui/components/molecules/` - Componentes compuestos
- **Organisms**: `ui/components/organisms/` - Secciones complejas

Ver detalles en [DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md)

## 🚨 Reglas Críticas

### 1. Loading States
✅ **USAR**: `ProgressView` nativo 
❌ **NO USAR**: `LottieView` para indicadores de carga

### 2. Import Combine en ViewModels
⚠️ **IMPORTANTE**: Siempre importar `Combine` en archivos ViewModel que usen `@Published`

```swift
// ✅ Correcto - ViewModel con import Combine
import Foundation
import Combine

@MainActor
final class MyViewModel: ObservableObject {
    @Published var data: [Item] = []
    @Published var isLoading = false
    // ...
}
```

Sin `import Combine`, el compilador mostrará errores como:
- "Type does not conform to protocol 'ObservableObject'"
- "Initializer 'init(wrappedValue:)' is not available due to missing import of defining module 'Combine'"

### 3. Main Actor en Repositories
⚠️ **IMPORTANTE**: Acceder a `@MainActor` managers desde Repositories

```swift
// ✅ Correcto
func fetchData(completion: @escaping @Sendable (Result<Data, Error>) -> Void) {
    let client = apolloClient

    Task { @MainActor in
        let jwt = AuthManager.shared.getAccessToken()
        let branchType = BranchTypeManager.shared.selectedType.rawValue

        client.fetch(query: query) { result in
            // ...
        }
    }
}
```

Ver [CONCURRENCY_PATTERNS.md](docs/CONCURRENCY_PATTERNS.md) para detalles completos.

### 4. PKPaymentAuthorizationControllerDelegate y Concurrencia
⚠️ **IMPORTANTE**: Implementar delegate methods sin `nonisolated` en `@MainActor` ViewModels

```swift
// ✅ Correcto - En @MainActor ViewModel
extension WalletViewModel: PKPaymentAuthorizationControllerDelegate {

    func paymentAuthorizationController(
        _ controller: PKPaymentAuthorizationController,
        didAuthorizePayment payment: PKPayment,
        handler completion: @escaping (PKPaymentAuthorizationResult) -> Void
    ) {
        Task {
            // Procesamiento async
            guard let jwt = await authManager.getAccessToken() else {
                completion(PKPaymentAuthorizationResult(status: .failure, errors: nil))
                return
            }

            do {
                // Llamadas async...
                completion(PKPaymentAuthorizationResult(status: .success, errors: nil))
            } catch {
                completion(PKPaymentAuthorizationResult(status: .failure, errors: nil))
            }
        }
    }
}
```

**Errores comunes a evitar**:
- ❌ NO usar `nonisolated` en delegate methods
- ❌ NO usar `Task.detached` con `@MainActor` dentro
- ❌ NO usar `nonisolated(unsafe)` para el completion handler
- ✅ Usar `Task {}` simple que hereda el MainActor del ViewModel

Ver `PaymentManager.swift` como referencia.

### 5. Una Repository por Pantalla
- Cada pantalla tiene su propio Repository
- Repository contiene SOLO las queries/mutations de esa pantalla
- Ejemplo: `HomeRepository` solo para `HomeView`

### 6. GraphQL Models vs UI Models
- **GraphQL Models**: Definidos en Repository (`*GraphQL` structs)
- **UI Models**: Definidos en `models/Models.swift` (`Product`, `Store`)
- ViewModel mapea GraphQL → UI Models

### 7. Letra escalable y accesibilidad
- Tamaños de letra con `.scaledFont(size:weight:design:relativeTo:)` (`ui/theme/Theme.swift`), no con
  `.font(.system(size:))`: crece con el tamaño de texto del sistema (Dynamic Type). Solo quedan fijos los
  tamaños calculados con la geometría (tarjeta HDR, carrusel 3D).
- Lo que se toca con `.onTapGesture` en vez de `Button` lleva `.accessibilityAddTraits(.isButton)` y una
  etiqueta (o `.accessibilityElement(children: .combine)` si es una tarjeta), y una zona de toque de 44 pt.

## 🔧 Helpers Principales

| Helper | Propósito | Ubicación |
|--------|-----------|-----------|
| `AuthManager` | Estado de autenticación (@MainActor) | `helpers/AuthManager.swift` |
| `BranchTypeManager` | Filtro de tipo de tienda (@MainActor) | `helpers/BranchTypeManager.swift` |
| `CartManager` | Carrito de compras | `helpers/CartManager.swift` |
| `UserLocationManager` | Ubicación del usuario | `helpers/UserLocationManager.swift` |
| `PaymentManager` | Integración Stripe | `helpers/PaymentManager.swift` |
| `OrderManager` | Gestión de pedidos | `helpers/OrderManager.swift` |

## 🌐 Backend

- **URL**: `https://llegobackend-production.up.railway.app/graphql`
- **Schema**: Ver `schema.graphqls`
- **Queries**: Ver archivos `*.graphql` en raíz

## 📦 Dependencias

Instaladas via SPM (Swift Package Manager):
- Apollo iOS 2.4.0 (upstream, versión exacta)
- ApolloAPI
- ApolloSQLite
- Lottie iOS
- Stripe iOS SDK

## 🧩 LlegoShared (lógica compartida en Kotlin)

La lógica de pedidos (estado, pago y permisos) vive en el repo `LlegoShared` (`../LlegoShared`) y entra como
paquete Swift local (`LlegoSharedLibrary`). `models/SharedOrderBridge.swift` es el puente con SwiftUI.
Plan de migración: `LlegoShared/docs/PLAN_MIGRACION.md`.

- El esquema de Xcode ejecuta `scripts/build-shared.sh` antes de cada build con la configuración de la app
  (Debug o Release) y copia el resultado a `LlegoShared/shared/SwiftPackage/Current`. Un Archive lleva Release.
- En un checkout nuevo ejecútalo una vez a mano (`scripts/build-shared.sh`): Xcode resuelve el paquete antes de
  la acción previa. Requiere JDK 21.
- Cada archivo que use miembros de esos tipos necesita `import LlegoShared`; los `switch` sobre sus enums
  necesitan `@unknown default`.
- CI: `ios-tests.yml` clona `brianmojena/LlegoShared` con el secreto `LLEGO_SHARED_TOKEN`.

## 🐛 Troubleshooting

### Regenerar código Apollo
```bash
rm -rf LlegoiOS/GraphQL/Operations
./apollo-ios-cli generate
# Xcode: Product → Clean Build Folder (Cmd+Shift+K)
```

### Actualizar schema
```bash
npx --yes @apollo/rover graph introspect \
  https://llegobackend-production.up.railway.app/graphql \
  > schema.graphqls
```

## 📖 Recursos

- [Apollo iOS Docs](https://www.apollographql.com/docs/ios/)
- [SwiftUI Docs](https://developer.apple.com/documentation/swiftui)
- [Stripe iOS SDK](https://stripe.com/docs/payments/accept-a-payment?platform=ios)

---

**Última actualización**: Enero 2025

## Contrato GraphQL con el backend (CI)

Las operaciones GraphQL de LlegoiOS son texto: si el backend renombra o quita un campo, o si
la app pide uno que no existe, el compilador no se entera y falla en el dispositivo del
usuario. Por eso el CI valida las operaciones contra el schema **real de producción**.

- **Qué comprueba.** `scripts/ci/validate_graphql_contract.py` descarga por introspección el
  schema de `https://llegobackend-production.up.railway.app/graphql` y valida todas las
  operaciones del repo:
  - los `.graphql` de la raíz y de `graphql/`, con fragments compartidos entre archivos;
  - las queries crudas en cadenas `"""` de Swift (`PaymentRepository`, `CreateOrderRepository`, `ConversationalSearchRepository`, ...).

  Termina con código 1 si alguna es inválida e indica operación, archivo, línea y motivo. `schema.graphqls` y el código generado por Apollo (`LlegoiOS/GraphQL`) se ignoran.
- **Cuándo corre.** `.github/workflows/graphql-contract.yml`: en cada push a `main`, en cada
  pull request y a diario (el backend puede cambiar sin que haya commits aquí). Solo usa
  `ubuntu-latest`: no compila la app ni usa runners de macOS.
- **En local** (hace falta Python 3.9+ y red):

  ```bash
  python3 -m pip install "graphql-core>=3.2,<3.3"
  python3 scripts/ci/validate_graphql_contract.py                  # contra producción
  LLEGO_GRAPHQL_URL=http://localhost:8000/graphql \
    python3 scripts/ci/validate_graphql_contract.py                # contra un backend local
  python3 scripts/ci/validate_graphql_contract.py --schema-file schema.graphqls  # sin red
  ```

  `-v` lista cada operación válida y `--strict` cuenta como error las operaciones que no se
  pueden validar (las que se arman en tiempo de ejecución con interpolación, que se avisan
  como "No validadas"). En el workflow, la variable de repositorio `LLEGO_GRAPHQL_URL`
  (opcional) cambia el endpoint.
- **Si falla.** `Cannot query field "x" on type "Y"` significa que producción no tiene ese
  campo: o es nuevo y el backend aún no se ha desplegado (no publiques esta app hasta que
  lo esté), o está mal escrito o ya se retiró (corrige la operación). Si falla en el
  workflow diario sin cambios aquí, el backend cambió algo que esta app usa: avisa al equipo
  del backend antes de que lo noten los usuarios.
- El script es idéntico en todos los repos cliente (iOS, Android, Business, Mensajeros, web
  y panel admin); si lo modificas, cópialo a los demás.
